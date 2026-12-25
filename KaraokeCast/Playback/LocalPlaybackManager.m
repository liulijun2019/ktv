//
//  LocalPlaybackManager.m
//  KaraokeCast
//

#import "LocalPlaybackManager.h"
#import "AppPaths.h"
#import "MKVRemuxer.h"
#import "CrashLogger.h"
#include <math.h>

NSString * const LocalPlaybackManagerStateDidChangeNotification = @"LocalPlaybackManagerStateDidChangeNotification";

@interface LocalPlaybackManager ()
@property (nonatomic, strong, readwrite) Song *currentSong;
@property (nonatomic, assign, readwrite) SongFileKind currentKind;
@property (nonatomic, assign, readwrite) LocalPlaybackState state;
@property (nonatomic, assign, readwrite) NSTimeInterval position;
@property (nonatomic, assign, readwrite) NSTimeInterval duration;
@property (nonatomic, assign, readwrite) BOOL hasActiveMedia;
@property (nonatomic, assign, readwrite) BOOL isVideo;
@property (nonatomic, copy, readwrite) NSString *lastErrorMessage;
@property (nonatomic, strong, readwrite) AVPlayer *player;
@property (nonatomic, strong) id timeObserver;
@property (nonatomic, strong) AVPlayerItem *observedItem;
@property (nonatomic, assign) BOOL pausedByUser;
@property (nonatomic, assign) NSInteger loadGeneration;
@end

@implementation LocalPlaybackManager

+ (instancetype)sharedManager {
    static LocalPlaybackManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[LocalPlaybackManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _state = LocalPlaybackStateIdle;
        _currentKind = SongFileKindVocal;
        _lastErrorMessage = @"";
        _player = [[AVPlayer alloc] init];
        _player.actionAtItemEnd = AVPlayerActionAtItemEndPause;

        // 允许静音键打开时也能出声音（K歌场景）
        [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback error:nil];

        __weak typeof(self) weakSelf = self;
        _timeObserver = [_player addPeriodicTimeObserverForInterval:CMTimeMake(1, 4)
                                                              queue:dispatch_get_main_queue()
                                                         usingBlock:^(CMTime time) {
            [weakSelf handleTimeTick:time];
        }];
    }
    return self;
}

+ (BOOL)isPlayableExtension:(NSString *)ext {
    static NSSet *playable = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        playable = [NSSet setWithArray:@[@"mp3", @"m4a", @"aac", @"wav", @"caf", @"aif", @"aiff", @"flac",
                                         @"mp4", @"m4v", @"mov"]];
    });
    return [playable containsObject:[ext lowercaseString]];
}

- (BOOL)isAudioExtension:(NSString *)ext {
    static NSSet *audio = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        audio = [NSSet setWithArray:@[@"mp3", @"m4a", @"aac", @"wav", @"caf", @"aif", @"aiff", @"flac"]];
    });
    return [audio containsObject:[ext lowercaseString]];
}

- (NSError *)errorWithMessage:(NSString *)message {
    return [NSError errorWithDomain:@"KaraokeCastLocalPlayback" code:-1
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"本机播放失败"}];
}

- (void)postStateChanged {
    [[NSNotificationCenter defaultCenter] postNotificationName:LocalPlaybackManagerStateDidChangeNotification object:nil];
}

#pragma mark - Public API

- (void)playSong:(Song *)song kind:(SongFileKind)kind completion:(void (^)(NSError *error))completion {
    if (!song) {
        if (completion) completion([self errorWithMessage:@"没有可播放的歌曲"]);
        return;
    }
    if (![song hasFileForKind:kind]) {
        NSString *msg = (kind == SongFileKindInst) ? @"这首歌没有伴唱/伴奏文件" : @"这首歌没有原唱文件";
        if (completion) completion([self errorWithMessage:msg]);
        return;
    }
    NSString *path = [song absolutePathForKind:kind];
    if (path.length == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
        if (completion) completion([self errorWithMessage:@"媒体文件不存在，可能已被删除或尚未下载完成"]);
        return;
    }
    NSString *ext = [[path pathExtension] lowercaseString];
    [CrashLogger logStep:[NSString stringWithFormat:@"local playSong kind=%ld ext=%@ file=%@", (long)kind, ext, path.lastPathComponent]];

    if ([[self class] isPlayableExtension:ext]) {
        [self preparePlaybackSessionWithSong:song kind:kind isVideo:![self isAudioExtension:ext]];
        [self beginPlayerItemWithPath:path completion:completion];
        return;
    }

    if ([ext isEqualToString:@"mkv"]) {
        // mkv：无损重封装为 mp4 缓存后用 AVPlayer 本机播放（首次需要几秒）
        NSString *cachePath = [self remuxCachePathForSourcePath:path];
        if ([[NSFileManager defaultManager] fileExistsAtPath:cachePath]) {
            [self preparePlaybackSessionWithSong:song kind:kind isVideo:YES];
            [self beginPlayerItemWithPath:cachePath completion:completion];
            return;
        }
        [self preparePlaybackSessionWithSong:song kind:kind isVideo:YES];
        [self postStateChanged];
        if (completion) completion(nil);
        NSInteger gen = self.loadGeneration;
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            NSError *err = nil;
            BOOL ok = [MKVRemuxer remuxMKVAtPath:path toMP4AtPath:cachePath error:&err];
            [CrashLogger logStep:[NSString stringWithFormat:@"remux result ok=%d err=%@", ok, err.localizedDescription ?: @""]];
            dispatch_async(dispatch_get_main_queue(), ^{
                typeof(self) strongSelf = weakSelf;
                if (!strongSelf || strongSelf.loadGeneration != gen) {
                    return;
                }
                if (!strongSelf.hasActiveMedia || strongSelf.state != LocalPlaybackStateBuffering) {
                    return; // 用户已停止 / 切歌 / 切换模式
                }
                if (!ok) {
                    strongSelf.state = LocalPlaybackStateError;
                    strongSelf.hasActiveMedia = NO;
                    NSString *reason = err.localizedDescription.length > 0 ? err.localizedDescription : @"仅支持 H.264 + AAC 编码";
                    strongSelf.lastErrorMessage = [NSString stringWithFormat:@"无法在本机播放 mkv：%@", reason];
                    [strongSelf postStateChanged];
                    return;
                }
                [strongSelf beginPlayerItemWithPath:cachePath completion:nil];
            });
        });
        return;
    }

    NSString *msg = [NSString stringWithFormat:@"本机播放器不支持 .%@ 格式视频，请改用「投屏电视」播放", ext];
    if (completion) completion([self errorWithMessage:msg]);
}

- (void)preparePlaybackSessionWithSong:(Song *)song kind:(SongFileKind)kind isVideo:(BOOL)isVideo {
    [self.player pause];
    [self detachItemObservers];
    self.loadGeneration++;
    self.currentSong = song;
    self.currentKind = kind;
    self.isVideo = isVideo;
    self.position = 0.0;
    self.duration = song.duration > 0 ? song.duration : 0.0;
    self.lastErrorMessage = @"";
    self.pausedByUser = NO;
    self.hasActiveMedia = YES;
    self.state = LocalPlaybackStateBuffering;
}

- (void)beginPlayerItemWithPath:(NSString *)path completion:(void (^)(NSError *error))completion {
    AVPlayerItem *item = [AVPlayerItem playerItemWithURL:[NSURL fileURLWithPath:path]];
    self.observedItem = item;
    [item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:nil];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(itemDidPlayToEnd:) name:AVPlayerItemDidPlayToEndTimeNotification object:item];
    [nc addObserver:self selector:@selector(itemFailedToPlay:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:item];

    [self.player replaceCurrentItemWithPlayerItem:item];
    [[AVAudioSession sharedInstance] setActive:YES error:nil];
    [self.player play];
    [self postStateChanged];
    if (completion) completion(nil);
}

/// mkv 重封装后的 mp4 缓存路径：Documents/remux/<vocal|inst>_<基础名>.mp4
- (NSString *)remuxCachePathForSourcePath:(NSString *)srcPath {
    NSString *dir = [[AppPaths documentsPath] stringByAppendingPathComponent:@"remux"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSArray<NSString *> *comps = srcPath.pathComponents;
    NSString *folder = comps.count >= 2 ? comps[comps.count - 2] : @"media";
    NSString *base = [[srcPath lastPathComponent] stringByDeletingPathExtension];
    NSString *name = [NSString stringWithFormat:@"%@_%@.mp4", folder, base];
    return [dir stringByAppendingPathComponent:name];
}

- (void)playWithCompletion:(void (^)(NSError *error))completion {
    if (!self.hasActiveMedia || !self.player.currentItem) {
        if (completion) completion([self errorWithMessage:@"当前没有可播放的内容"]);
        return;
    }
    if (self.state == LocalPlaybackStateStopped || self.state == LocalPlaybackStateError) {
        [self.player seekToTime:kCMTimeZero];
        self.position = 0.0;
        if (self.state == LocalPlaybackStateError) {
            self.state = LocalPlaybackStateBuffering;
        }
    }
    self.pausedByUser = NO;
    self.lastErrorMessage = @"";
    [[AVAudioSession sharedInstance] setActive:YES error:nil];
    [self.player play];
    if (self.state == LocalPlaybackStatePaused || self.state == LocalPlaybackStateStopped) {
        self.state = LocalPlaybackStatePlaying;
    }
    [self postStateChanged];
    if (completion) completion(nil);
}

- (void)pauseWithCompletion:(void (^)(NSError *error))completion {
    self.pausedByUser = YES;
    [self.player pause];
    if (self.state == LocalPlaybackStatePlaying || self.state == LocalPlaybackStateBuffering) {
        self.state = LocalPlaybackStatePaused;
    }
    [self postStateChanged];
    if (completion) completion(nil);
}

- (void)stopWithCompletion:(void (^)(NSError *error))completion {
    self.pausedByUser = YES;
    [self.player pause];
    if (self.player.currentItem) {
        [self.player seekToTime:kCMTimeZero];
    }
    self.position = 0.0;
    if (self.hasActiveMedia) {
        self.state = LocalPlaybackStateStopped;
    }
    [self postStateChanged];
    if (completion) completion(nil);
}

- (void)seekToSeconds:(NSTimeInterval)seconds completion:(void (^)(NSError *error))completion {
    if (!self.player.currentItem || self.state == LocalPlaybackStateIdle) {
        if (completion) completion([self errorWithMessage:@"当前没有可定位的媒体"]);
        return;
    }
    double dur = self.duration;
    double target = seconds;
    if (dur > 0) {
        target = MAX(0.0, MIN(seconds, dur));
    } else {
        target = MAX(0.0, seconds);
    }
    __weak typeof(self) weakSelf = self;
    [self.player seekToTime:CMTimeMakeWithSeconds(target, NSEC_PER_SEC)
            toleranceBefore:kCMTimeZero
             toleranceAfter:kCMTimeZero
          completionHandler:^(BOOL finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            strongSelf.position = target;
            [strongSelf postStateChanged];
            if (completion) completion(nil);
        });
    }];
}

#pragma mark - Player item observation

- (void)detachItemObservers {
    if (!self.observedItem) {
        return;
    }
    @try {
        [self.observedItem removeObserver:self forKeyPath:@"status"];
    } @catch (NSException *exception) {
    }
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc removeObserver:self name:AVPlayerItemDidPlayToEndTimeNotification object:self.observedItem];
    [nc removeObserver:self name:AVPlayerItemFailedToPlayToEndTimeNotification object:self.observedItem];
    self.observedItem = nil;
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary<NSKeyValueChangeKey, id> *)change context:(void *)context {
    if (![object isKindOfClass:[AVPlayerItem class]] || object != self.observedItem) {
        return;
    }
    AVPlayerItem *item = (AVPlayerItem *)object;
    if (item.status == AVPlayerItemStatusReadyToPlay) {
        double d = CMTimeGetSeconds(item.duration);
        if (!isnan(d) && isfinite(d) && d > 0) {
            self.duration = d;
        }
        if (!self.pausedByUser && (self.state == LocalPlaybackStateBuffering || self.state == LocalPlaybackStatePlaying)) {
            self.state = LocalPlaybackStatePlaying;
            [self.player play];
        }
        [self postStateChanged];
    } else if (item.status == AVPlayerItemStatusFailed) {
        self.state = LocalPlaybackStateError;
        self.hasActiveMedia = NO;
        self.lastErrorMessage = item.error.localizedDescription.length > 0 ? item.error.localizedDescription : @"本机播放失败（不支持的格式或文件损坏）";
        [self postStateChanged];
    }
}

- (void)handleTimeTick:(CMTime)time {
    if (!self.observedItem) {
        return;
    }
    if (self.state != LocalPlaybackStatePlaying && self.state != LocalPlaybackStateBuffering && self.state != LocalPlaybackStatePaused) {
        return;
    }
    double t = CMTimeGetSeconds(time);
    if (!isnan(t) && isfinite(t) && t >= 0) {
        self.position = t;
    }
    AVPlayerItem *item = self.player.currentItem;
    if (item) {
        double d = CMTimeGetSeconds(item.duration);
        if (!isnan(d) && isfinite(d) && d > 0) {
            self.duration = d;
        }
    }
    [self postStateChanged];
}

- (void)itemDidPlayToEnd:(NSNotification *)note {
    if (note.object != self.observedItem) {
        return;
    }
    self.position = self.duration;
    self.state = LocalPlaybackStateStopped;
    [self postStateChanged];
}

- (void)itemFailedToPlay:(NSNotification *)note {
    if (note.object != self.observedItem) {
        return;
    }
    NSError *error = note.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey];
    self.state = LocalPlaybackStateError;
    self.hasActiveMedia = NO;
    self.lastErrorMessage = error.localizedDescription.length > 0 ? error.localizedDescription : @"本机播放中断";
    [self postStateChanged];
}

@end
