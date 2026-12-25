//
//  DLNAManager.m
//  KaraokeCast
//

#import "DLNAManager.h"
#import "AppPaths.h"
#import "CacheManager.h"
#import "DatabaseManager.h"
#import "MD5Util.h"
#import "NetworkUtils.h"
#import "SSDPDiscovery.h"
#import "UPnPSoapClient.h"
#include <math.h>

NSString * const DLNAManagerStateDidChangeNotification = @"DLNAManagerStateDidChangeNotification";
static NSString * const kLastDeviceKey = @"ktv.last.dlna.device";

static NSError *dlnaError(NSString *message) {
    return [NSError errorWithDomain:@"KaraokeCastDLNA" code:-1
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"投屏失败"}];
}

@interface DLNAManager ()
@property (nonatomic, strong, readwrite) DLNADevice *currentDevice;
@property (nonatomic, strong, readwrite) HTTPServer *httpServer;
@property (nonatomic, strong, readwrite) Song *currentSong;
@property (nonatomic, assign, readwrite) SongFileKind currentKind;
@property (nonatomic, assign, readwrite) DLNAPlaybackState playbackState;
@property (nonatomic, assign, readwrite) NSTimeInterval position;
@property (nonatomic, assign, readwrite) NSTimeInterval duration;
@property (nonatomic, assign, readwrite) BOOL hasActiveMedia;
@property (nonatomic, copy, readwrite) NSString *lastErrorMessage;
@property (nonatomic, strong) NSTimer *pollTimer;
@property (nonatomic, assign) NSInteger pollTick;
@property (nonatomic, assign) NSInteger positionFailCount;
@property (nonatomic, assign) BOOL positionFallback; // 电视不支持 GetPositionInfo 时用本地时钟兜底
@property (nonatomic, assign) BOOL pollInFlight;
@property (nonatomic, assign) NSInteger castGeneration;
@end

@implementation DLNAManager

+ (instancetype)sharedManager {
    static DLNAManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[DLNAManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _httpServer = [[HTTPServer alloc] init];
        _playbackState = DLNAPlaybackStateIdle;
        _lastErrorMessage = @"";
        [self restoreLastDevice];
    }
    return self;
}

- (void)dealloc {
    [_pollTimer invalidate];
}

#pragma mark - Notification

- (void)notifyState {
    if ([NSThread isMainThread]) {
        [[NSNotificationCenter defaultCenter] postNotificationName:DLNAManagerStateDidChangeNotification object:self];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:DLNAManagerStateDidChangeNotification object:self];
        });
    }
}

#pragma mark - Device selection / persistence

- (void)restoreLastDevice {
    NSString *json = [[NSUserDefaults standardUserDefaults] stringForKey:kLastDeviceKey];
    if (json.length == 0) {
        return;
    }
    NSData *data = [json dataUsingEncoding:NSUTF8StringEncoding];
    id dict = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if ([dict isKindOfClass:[NSDictionary class]]) {
        _currentDevice = [DLNADevice deviceWithDictionary:dict];
    }
}

- (void)selectDevice:(DLNADevice *)device {
    self.currentDevice = device;
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (device) {
        NSData *data = [NSJSONSerialization dataWithJSONObject:[device dictionaryRepresentation] options:0 error:nil];
        NSString *json = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        [defaults setObject:json ?: @"" forKey:kLastDeviceKey];
    } else {
        [defaults removeObjectForKey:kLastDeviceKey];
    }
    [defaults synchronize];
    [self notifyState];
}

- (void)clearDevice {
    [self selectDevice:nil];
}

- (void)discoverDevicesWithCompletion:(void (^)(NSArray<DLNADevice *> *))completion {
    [SSDPDiscovery discoverWithTimeout:4.0 completion:completion];
}

#pragma mark - Casting

- (void)setPlaybackState:(DLNAPlaybackState)state errorMessage:(NSString *)message {
    self.playbackState = state;
    if (state == DLNAPlaybackStateError) {
        self.lastErrorMessage = message.length > 0 ? message : @"投屏出错";
    } else {
        self.lastErrorMessage = @"";
    }
}

- (void)castSong:(Song *)song kind:(SongFileKind)kind completion:(void (^)(NSError *))completion {
    void (^done)(NSError *) = ^(NSError *error) {
        if (completion) {
            completion(error);
        }
    };
    if (!song) {
        done(dlnaError(@"歌曲不存在"));
        return;
    }
    if (!self.currentDevice || self.currentDevice.avTransportControlURL.length == 0) {
        done(dlnaError(@"尚未选择投屏设备"));
        return;
    }
    if (![song hasFileForKind:kind]) {
        done(dlnaError(kind == SongFileKindInst ? @"该歌曲没有伴奏文件" : @"该歌曲没有原唱文件"));
        return;
    }
    NSString *absPath = [song absolutePathForKind:kind];
    if (![[NSFileManager defaultManager] fileExistsAtPath:absPath]) {
        done(dlnaError(@"媒体文件不存在，请重新扫描曲库"));
        return;
    }

    self.castGeneration++;
    NSInteger gen = self.castGeneration;

    self.currentSong = song;
    self.currentKind = kind;
    self.position = 0;
    self.duration = song.duration > 0 ? song.duration : 0;
    self.positionFailCount = 0;
    self.positionFallback = NO;
    [self setPlaybackState:DLNAPlaybackStateTransitioning errorMessage:nil];
    [self notifyState];

    // file_md5 / file_size 对应主文件：仅当本次播放的文件就是主文件时做完整性校验
    BOOL shouldVerify = (song.fileMd5.length > 0)
        && [[song primaryRelativePath] isEqualToString:[song relativePathForKind:kind]];

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *mismatch = nil;
        if (shouldVerify) {
            NSString *md5 = [MD5Util md5OfFileAtPath:absPath];
            if (md5.length == 0 || ![md5 isEqualToString:song.fileMd5]) {
                mismatch = @"文件校验失败，已标记为损坏，请重新下载";
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (gen != self.castGeneration) {
                return; // 已被新的投屏请求取代
            }
            if (mismatch) {
                [[CacheManager sharedManager] markSongCorrupted:song.songId];
                self.hasActiveMedia = NO;
                [self setPlaybackState:DLNAPlaybackStateError errorMessage:mismatch];
                [self notifyState];
                done(dlnaError(mismatch));
                return;
            }
            [[CacheManager sharedManager] clearCorruptedFlag:song.songId];
            [self startCastingSong:song kind:kind absPath:absPath generation:gen completion:done];
        });
    });
}

- (void)startCastingSong:(Song *)song kind:(SongFileKind)kind absPath:(NSString *)absPath generation:(NSInteger)gen completion:(void (^)(NSError *))completion {
    if (![self.httpServer start] || !self.httpServer.isRunning) {
        self.hasActiveMedia = NO;
        [self setPlaybackState:DLNAPlaybackStateError errorMessage:@"无法启动内置 HTTP 服务"];
        [self notifyState];
        completion(dlnaError(@"无法启动内置 HTTP 服务（端口被占用）"));
        return;
    }
    NSString *ip = [NetworkUtils localIPv4Address];
    NSString *folder = [Song kindFolderName:kind];
    NSString *fileName = [absPath lastPathComponent];
    // http://<iPad IP>:<端口>/<vocal|inst>/<URL 编码后的文件名>
    NSString *urlString = [NSString stringWithFormat:@"http://%@:%u/%@/%@",
                           ip, (unsigned)self.httpServer.port, folder, [NetworkUtils urlEncode:fileName]];
    NSString *mime = [AppPaths mimeTypeForPath:absPath];
    BOOL isVideo = [[mime lowercaseString] hasPrefix:@"video/"];
    NSString *didl = [self buildDIDLWithTitle:song.displayTitle artist:song.displayArtist url:urlString mime:mime isVideo:isVideo itemId:song.songId];

    DLNADevice *device = self.currentDevice;
    NSString *controlURL = device.avTransportControlURL;
    self.hasActiveMedia = YES;
    self.pollTick = 0;
    self.positionFailCount = 0;
    self.positionFallback = NO;
    [self setPlaybackState:DLNAPlaybackStateTransitioning errorMessage:nil];
    [self notifyState];

    __weak typeof(self) weakSelf = self;
    // ④ SetAVTransportURI：把内置 HTTP 服务的视频地址交给电视
    [UPnPSoapClient callAction:@"SetAVTransportURI"
                   serviceType:UPnPServiceAVTransport
                    controlURL:controlURL
                     arguments:@[@[@"InstanceID", @"0"],
                                 @[@"CurrentURI", urlString],
                                 @[@"CurrentURIMetaData", didl]]
                    completion:^(NSDictionary<NSString *, NSString *> *response, NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        if (gen != strongSelf.castGeneration) {
            return;
        }
        if (error) {
            strongSelf.hasActiveMedia = NO;
            [strongSelf setPlaybackState:DLNAPlaybackStateError errorMessage:error.localizedDescription];
            [strongSelf notifyState];
            completion(error);
            return;
        }
        // ⑤ Play
        [UPnPSoapClient callAction:@"Play"
                       serviceType:UPnPServiceAVTransport
                        controlURL:controlURL
                         arguments:@[@[@"InstanceID", @"0"], @[@"Speed", @"1"]]
                        completion:^(NSDictionary<NSString *, NSString *> *playResponse, NSError *playError) {
            typeof(self) strongSelf2 = weakSelf;
            if (!strongSelf2) {
                return;
            }
            if (gen != strongSelf2.castGeneration) {
                return;
            }
            if (playError) {
                strongSelf2.hasActiveMedia = NO;
                [strongSelf2 setPlaybackState:DLNAPlaybackStateError errorMessage:playError.localizedDescription];
                [strongSelf2 notifyState];
                completion(playError);
                return;
            }
            [strongSelf2 setPlaybackState:DLNAPlaybackStatePlaying errorMessage:nil];
            strongSelf2.position = 0;
            [strongSelf2 startPolling];
            [strongSelf2 notifyState];
            [[DatabaseManager sharedManager] recordPlayForSongId:song.songId];
            completion(nil);
        }];
    }];
}

- (NSString *)buildDIDLWithTitle:(NSString *)title artist:(NSString *)artist url:(NSString *)url mime:(NSString *)mime isVideo:(BOOL)isVideo itemId:(NSInteger)itemId {
    NSString *escTitle = [UPnPSoapClient escapeXML:title ?: @""];
    NSString *escArtist = [UPnPSoapClient escapeXML:artist ?: @""];
    NSString *escURL = [UPnPSoapClient escapeXML:url ?: @""];
    NSString *cls = isVideo ? @"object.item.videoItem" : @"object.item.audioItem.musicTrack";
    // 生成的 DIDL-Lite XML 会作为 CurrentURIMetaData 的值，再由 SOAP 客户端整体做一次 XML 转义
    return [NSString stringWithFormat:
            @"<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" "
            @"xmlns:dc=\"http://purl.org/dc/elements/1.1/\" "
            @"xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\">"
            @"<item id=\"%ld\" parentID=\"-1\" restricted=\"1\">"
            @"<dc:title>%@</dc:title>"
            @"<upnp:artist>%@</upnp:artist>"
            @"<upnp:class>%@</upnp:class>"
            @"<res protocolInfo=\"http-get:*:%@:*\">%@</res>"
            @"</item></DIDL-Lite>",
            (long)itemId, escTitle, escArtist, cls, mime ?: @"video/mp4", escURL];
}

#pragma mark - Transport controls

- (void)sendControlAction:(NSString *)action
                arguments:(NSArray<NSArray<NSString *> *> *)arguments
                onSuccess:(void (^)(void))onSuccess
               completion:(void (^)(NSError *))completion {
    if (!self.currentDevice || self.currentDevice.avTransportControlURL.length == 0) {
        if (completion) {
            completion(dlnaError(@"尚未选择投屏设备"));
        }
        return;
    }
    __weak typeof(self) weakSelf = self;
    [UPnPSoapClient callAction:action
                   serviceType:UPnPServiceAVTransport
                    controlURL:self.currentDevice.avTransportControlURL
                     arguments:arguments
                    completion:^(NSDictionary<NSString *, NSString *> *response, NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        if (!error && onSuccess) {
            onSuccess();
        }
        if (error) {
            strongSelf.lastErrorMessage = error.localizedDescription;
        }
        [strongSelf notifyState];
        if (completion) {
            completion(error);
        }
    }];
}

- (void)playWithCompletion:(void (^)(NSError *))completion {
    __weak typeof(self) weakSelf = self;
    [self sendControlAction:@"Play"
                  arguments:@[@[@"InstanceID", @"0"], @[@"Speed", @"1"]]
                  onSuccess:^{
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.hasActiveMedia = YES;
        strongSelf.positionFailCount = 0;
        [strongSelf setPlaybackState:DLNAPlaybackStatePlaying errorMessage:nil];
        [strongSelf startPolling];
    }
                 completion:completion];
}

- (void)pauseWithCompletion:(void (^)(NSError *))completion {
    __weak typeof(self) weakSelf = self;
    [self sendControlAction:@"Pause"
                  arguments:@[@[@"InstanceID", @"0"]]
                  onSuccess:^{
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf setPlaybackState:DLNAPlaybackStatePaused errorMessage:nil];
    }
                 completion:completion];
}

- (void)stopWithCompletion:(void (^)(NSError *))completion {
    __weak typeof(self) weakSelf = self;
    [self sendControlAction:@"Stop"
                  arguments:@[@[@"InstanceID", @"0"]]
                  onSuccess:^{
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.hasActiveMedia = NO;
        [strongSelf stopPolling];
        [strongSelf setPlaybackState:DLNAPlaybackStateStopped errorMessage:nil];
    }
                 completion:completion];
}

- (void)seekToSeconds:(NSTimeInterval)seconds completion:(void (^)(NSError *))completion {
    if (seconds < 0) {
        seconds = 0;
    }
    if (self.duration > 0 && seconds > self.duration) {
        seconds = self.duration;
    }
    NSString *target = [DLNAManager formatTime:seconds];
    __weak typeof(self) weakSelf = self;
    [self sendControlAction:@"Seek"
                  arguments:@[@[@"InstanceID", @"0"], @[@"Unit", @"REL_TIME"], @[@"Target", target]]
                  onSuccess:^{
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.position = seconds;
    }
                 completion:completion];
}

#pragma mark - Position polling (歌词同步)

- (void)startPolling {
    if (self.pollTimer) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    self.pollTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
        [weakSelf pollOnce];
    }];
}

- (void)stopPolling {
    [self.pollTimer invalidate];
    self.pollTimer = nil;
    self.pollInFlight = NO;
}

- (void)refreshNow {
    [self pollOnce];
}

- (void)pollOnce {
    if (!self.hasActiveMedia || !self.currentDevice) {
        return;
    }
    if (self.pollInFlight) {
        return;
    }
    if (self.playbackState == DLNAPlaybackStateIdle || self.playbackState == DLNAPlaybackStateStopped || self.playbackState == DLNAPlaybackStateError) {
        return;
    }
    self.pollTick++;

    // 降级模式：电视不支持 GetPositionInfo → 用本地时钟推进，每 5 秒重试一次真实进度
    if (self.positionFallback && (self.pollTick % 5) != 0) {
        if (self.playbackState == DLNAPlaybackStatePlaying) {
            self.position += 1.0;
            if (self.duration > 0 && self.position > self.duration) {
                self.position = self.duration;
            }
        }
        [self notifyState];
        return;
    }

    self.pollInFlight = YES;
    __weak typeof(self) weakSelf = self;
    NSString *controlURL = self.currentDevice.avTransportControlURL;
    // GetPositionInfo：获取电视端播放进度，用于歌词同步
    [UPnPSoapClient callAction:@"GetPositionInfo"
                   serviceType:UPnPServiceAVTransport
                    controlURL:controlURL
                     arguments:@[@[@"InstanceID", @"0"]]
                    completion:^(NSDictionary<NSString *, NSString *> *response, NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        strongSelf.pollInFlight = NO;
        if (!strongSelf.hasActiveMedia) {
            return;
        }
        if (error) {
            strongSelf.positionFailCount++;
            if (strongSelf.positionFailCount >= 3) {
                strongSelf.positionFallback = YES;
            }
            [strongSelf notifyState];
            return;
        }
        strongSelf.positionFailCount = 0;
        strongSelf.positionFallback = NO;
        NSTimeInterval pos = [DLNAManager secondsFromTimeString:response[@"RelTime"]];
        if (pos >= 0) {
            strongSelf.position = pos;
        }
        NSTimeInterval dur = [DLNAManager secondsFromTimeString:response[@"TrackDuration"]];
        if (dur > 0) {
            strongSelf.duration = dur;
        }
        [strongSelf notifyState];
        // 每 2 个 tick 查询一次传输状态
        if ((strongSelf.pollTick % 2) == 0) {
            [strongSelf queryTransportState];
        }
    }];
}

- (void)queryTransportState {
    if (!self.hasActiveMedia || !self.currentDevice) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    [UPnPSoapClient callAction:@"GetTransportInfo"
                   serviceType:UPnPServiceAVTransport
                    controlURL:self.currentDevice.avTransportControlURL
                     arguments:@[@[@"InstanceID", @"0"]]
                    completion:^(NSDictionary<NSString *, NSString *> *response, NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.hasActiveMedia) {
            return;
        }
        if (error || !response) {
            return;
        }
        NSString *state = response[@"CurrentTransportState"] ?: @"";
        if ([state isEqualToString:@"PLAYING"]) {
            if (strongSelf.playbackState != DLNAPlaybackStatePlaying) {
                [strongSelf setPlaybackState:DLNAPlaybackStatePlaying errorMessage:nil];
                [strongSelf notifyState];
            }
        } else if ([state hasPrefix:@"PAUSED"]) {
            if (strongSelf.playbackState != DLNAPlaybackStatePaused) {
                [strongSelf setPlaybackState:DLNAPlaybackStatePaused errorMessage:nil];
                [strongSelf notifyState];
            }
        } else if ([state isEqualToString:@"STOPPED"] || [state isEqualToString:@"NO_MEDIA_PRESENT"]) {
            // 刚投屏的前 4 秒忽略 STOPPED（部分电视起播较慢）
            if (strongSelf.pollTick >= 4) {
                strongSelf.hasActiveMedia = NO;
                [strongSelf stopPolling];
                [strongSelf setPlaybackState:DLNAPlaybackStateStopped errorMessage:nil];
                [strongSelf notifyState];
            }
        } else if ([state isEqualToString:@"TRANSITIONING"]) {
            if (strongSelf.playbackState == DLNAPlaybackStatePlaying) {
                [strongSelf setPlaybackState:DLNAPlaybackStateTransitioning errorMessage:nil];
                [strongSelf notifyState];
            }
        }
    }];
}

#pragma mark - Time helpers

+ (NSString *)formatTime:(NSTimeInterval)seconds {
    if (seconds < 0 || isnan(seconds) || isinf(seconds)) {
        seconds = 0;
    }
    NSInteger total = (NSInteger)seconds;
    NSInteger h = total / 3600;
    NSInteger m = (total % 3600) / 60;
    NSInteger s = total % 60;
    return [NSString stringWithFormat:@"%02ld:%02ld:%02ld", (long)h, (long)m, (long)s];
}

/// "HH:MM:SS[.fff]" / "MM:SS" → 秒；非法或 NOT_IMPLEMENTED 返回 -1
+ (NSTimeInterval)secondsFromTimeString:(NSString *)timeString {
    if (timeString.length == 0) {
        return -1;
    }
    NSString *trimmed = [timeString stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([trimmed rangeOfString:@":"].location == NSNotFound) {
        return -1;
    }
    NSArray<NSString *> *parts = [trimmed componentsSeparatedByString:@":"];
    double total = 0;
    if (parts.count == 3) {
        total = [parts[0] doubleValue] * 3600.0 + [parts[1] doubleValue] * 60.0 + [parts[2] doubleValue];
    } else if (parts.count == 2) {
        total = [parts[0] doubleValue] * 60.0 + [parts[1] doubleValue];
    } else {
        return -1;
    }
    if (isnan(total) || total < 0) {
        return -1;
    }
    return total;
}

@end
