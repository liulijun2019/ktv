//
//  KTVQueueManager.m
//  KaraokeCast
//

#import "KTVQueueManager.h"
#import "DatabaseManager.h"
#import "DownloadManager.h"
#import "LocalPlaybackManager.h"
#import "DLNAManager.h"
#import "SongPairDownloader.h"
#import "AppPaths.h"

NSString * const KTVQueueDidChangeNotification = @"KTVQueueDidChangeNotification";
NSString * const KTVQueuePlaybackErrorNotification = @"KTVQueuePlaybackErrorNotification";
NSString * const KTVShowPlayerNotification = @"KTVShowPlayerNotification";
NSString * const KTVOpenDevicePickerNotification = @"KTVOpenDevicePickerNotification";
NSString * const KTVFullscreenDidChangeNotification = @"KTVFullscreenDidChangeNotification";
NSString * const KTVSwitchTabNotification = @"KTVSwitchTabNotification";

static NSString * const kOutputModeKey = @"ktv.output.mode";
static const NSUInteger kQueueLimit = 50;

@implementation KTVQueueItem
@end

@interface KTVQueueManager ()
@property (nonatomic, strong, readwrite) KTVQueueItem *currentItem;
@property (nonatomic, strong) NSMutableArray<KTVQueueItem *> *waiting;
@property (nonatomic, assign, readwrite) KTVOutputMode outputMode;
@property (nonatomic, assign) SongFileKind prefKind;
@property (nonatomic, assign) NSTimeInterval suppressAutoNextUntil;
@property (nonatomic, strong, readwrite) NSError *lastError;
@property (nonatomic, assign) NSTimeInterval lastPendingPostTime;
@property (nonatomic, assign) BOOL reportedErrorForCurrent;
@end

@implementation KTVQueueManager

+ (instancetype)sharedManager {
    static KTVQueueManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[KTVQueueManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _waiting = [NSMutableArray array];
        _prefKind = SongFileKindInst; // KTV 默认伴奏优先
        NSNumber *saved = [[NSUserDefaults standardUserDefaults] objectForKey:kOutputModeKey];
        if (saved) {
            _outputMode = (saved.integerValue == KTVOutputModeLocal) ? KTVOutputModeLocal : KTVOutputModeCast;
        } else {
            _outputMode = ([DLNAManager sharedManager].currentDevice != nil) ? KTVOutputModeCast : KTVOutputModeLocal;
        }
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(playbackStateChanged:) name:LocalPlaybackManagerStateDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(playbackStateChanged:) name:DLNAManagerStateDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(downloadDidUpdate:) name:DownloadManagerDidUpdateNotification object:nil];
    }
    return self;
}

#pragma mark - Properties

- (NSArray<KTVQueueItem *> *)waitingItems {
    return [self.waiting copy];
}

- (NSUInteger)queuedCount {
    return (self.currentItem ? 1 : 0) + self.waiting.count;
}

- (NSString *)deviceName {
    if (self.outputMode == KTVOutputModeLocal) {
        return @"本机";
    }
    NSString *name = [DLNAManager sharedManager].currentDevice.displayName;
    return name.length > 0 ? name : @"未选择设备";
}

- (void)postChange {
    if ([NSThread isMainThread]) {
        [[NSNotificationCenter defaultCenter] postNotificationName:KTVQueueDidChangeNotification object:nil];
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:KTVQueueDidChangeNotification object:nil];
        });
    }
}

#pragma mark - Helpers

- (Song *)songForItem:(KTVQueueItem *)item {
    if (!item || item.songId <= 0) {
        return nil;
    }
    return [[DatabaseManager sharedManager] songById:item.songId];
}

- (void)refreshItem:(KTVQueueItem *)item fromSong:(Song *)song {
    if (!item || !song) {
        return;
    }
    item.title = song.title;
    item.artist = song.artist;
    item.duration = song.duration;
    item.hasVocal = song.hasVocal;
    item.hasInst = song.hasInst;
    item.hasLyrics = song.hasLyrics;
    NSString *ext = [[song primaryRelativePath] pathExtension];
    if (ext.length > 0) {
        item.mediaExtension = [ext lowercaseString];
    }
}

- (SongFileKind)preferredKindForSong:(Song *)song {
    if (self.prefKind == SongFileKindVocal && song.hasVocal) {
        return SongFileKindVocal;
    }
    if (song.hasInst) {
        return SongFileKindInst;
    }
    return SongFileKindVocal;
}

#pragma mark - Queue operations

- (BOOL)addLocalSong:(Song *)song {
    if (!song || song.songId <= 0) {
        return NO;
    }
    if (self.queuedCount >= kQueueLimit) {
        return NO;
    }
    KTVQueueItem *item = [[KTVQueueItem alloc] init];
    item.qid = [[NSUUID UUID] UUIDString];
    item.songId = song.songId;
    item.title = song.title;
    item.artist = song.artist;
    item.duration = song.duration;
    item.hasVocal = song.hasVocal;
    item.hasInst = song.hasInst;
    item.hasLyrics = song.hasLyrics;
    item.mediaExtension = [[song primaryRelativePath] pathExtension];
    item.ready = YES;
    item.playingKind = [self preferredKindForSong:song];
    [self.waiting addObject:item];
    [self postChange];
    [self tryAutoStart];
    return YES;
}

- (void)orderOnlineSong:(OnlineSong *)song completion:(void (^)(NSUInteger queued, NSString *message))completion {
    if (!song) {
        if (completion) completion(0, @"歌曲信息无效");
        return;
    }
    if (self.queuedCount >= kQueueLimit) {
        if (completion) completion(0, @"已点列表最多 50 首，请先切歌或删除");
        return;
    }
    NSString *title = [song cleanTitle];
    if (title.length == 0) {
        title = song.title ?: @"";
    }
    NSString *artist = song.artist ?: @"";

    KTVQueueItem *item = [[KTVQueueItem alloc] init];
    item.qid = [[NSUUID UUID] UUIDString];
    item.songId = 0;
    item.title = title;
    item.artist = artist;
    item.duration = song.duration;
    item.hasVocal = YES;
    item.hasInst = YES;
    item.hasLyrics = YES;
    item.mediaExtension = @"mkv";
    item.ready = NO;
    item.playingKind = SongFileKindInst;
    [self.waiting addObject:item];
    [self postChange];

    __weak typeof(self) weakSelf = self;
    [[SongPairDownloader sharedDownloader] downloadTitle:title artist:artist parts:SongPairPartAll completion:^(NSUInteger queued, NSString *message) {
        typeof(self) strongSelf = weakSelf;
        if (completion) {
            completion(queued, message);
        }
        if (strongSelf) {
            // 可能曲库里早就有了（不产生新下载）：立刻检查并标记就绪
            [strongSelf checkPendingItems];
        }
    }];
}

- (void)pinItemWithId:(NSString *)qid {
    if (qid.length == 0) {
        return;
    }
    NSInteger index = NSNotFound;
    for (NSUInteger i = 0; i < self.waiting.count; i++) {
        if ([self.waiting[i].qid isEqualToString:qid]) {
            index = (NSInteger)i;
            break;
        }
    }
    if (index == NSNotFound || index == 0) {
        return;
    }
    KTVQueueItem *item = self.waiting[(NSUInteger)index];
    [self.waiting removeObjectAtIndex:(NSUInteger)index];
    [self.waiting insertObject:item atIndex:0];
    [self postChange];
}

- (void)deleteItemWithId:(NSString *)qid {
    if (qid.length == 0) {
        return;
    }
    if (self.currentItem && [self.currentItem.qid isEqualToString:qid]) {
        [self nextSong]; // 删除正在播放：自动切下一首
        return;
    }
    for (NSUInteger i = 0; i < self.waiting.count; i++) {
        if ([self.waiting[i].qid isEqualToString:qid]) {
            [self.waiting removeObjectAtIndex:i];
            break;
        }
    }
    [self postChange];
    [self tryAutoStart];
}

- (void)clearWaitingItems {
    [self.waiting removeAllObjects];
    [self postChange];
}

- (void)playItemWithId:(NSString *)qid {
    if (qid.length == 0) {
        return;
    }
    NSInteger index = NSNotFound;
    for (NSUInteger i = 0; i < self.waiting.count; i++) {
        if ([self.waiting[i].qid isEqualToString:qid]) {
            index = (NSInteger)i;
            break;
        }
    }
    if (index == NSNotFound) {
        return;
    }
    KTVQueueItem *item = self.waiting[(NSUInteger)index];
    if (!item.ready) {
        return;
    }
    [self.waiting removeObjectAtIndex:(NSUInteger)index];
    [self stopActivePlayback];
    self.currentItem = nil;
    [self startPlayingItem:item];
}

#pragma mark - Playback control

- (void)tryAutoStart {
    if (self.currentItem) {
        return;
    }
    if (self.waiting.count == 0) {
        return;
    }
    KTVQueueItem *first = self.waiting[0];
    if (!first.ready) {
        return;
    }
    [self.waiting removeObjectAtIndex:0];
    [self startPlayingItem:first];
}

- (void)startPlayingItem:(KTVQueueItem *)item {
    if (!item) {
        return;
    }
    Song *song = [self songForItem:item];
    if (!song) {
        // 歌曲已被删除：丢掉这一首，继续下一首
        self.currentItem = nil;
        [self postChange];
        [self tryAutoStart];
        return;
    }
    [self refreshItem:item fromSong:song];
    SongFileKind kind = [self preferredKindForSong:song];
    item.playingKind = kind;
    self.currentItem = item;
    self.lastError = nil;
    self.reportedErrorForCurrent = NO;
    self.suppressAutoNextUntil = [[NSDate date] timeIntervalSinceReferenceDate] + 1.2;
    [self postChange];

    __weak typeof(self) weakSelf = self;
    if (self.outputMode == KTVOutputModeLocal) {
        [[LocalPlaybackManager sharedManager] playSong:song kind:kind completion:^(NSError *error) {
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.currentItem != item) {
                return;
            }
            if (error) {
                strongSelf.lastError = error;
                [strongSelf postChange];
                [[NSNotificationCenter defaultCenter] postNotificationName:KTVQueuePlaybackErrorNotification object:error];
            }
        }];
    } else {
        if (![DLNAManager sharedManager].currentDevice) {
            [[NSNotificationCenter defaultCenter] postNotificationName:KTVOpenDevicePickerNotification object:nil];
            return;
        }
        [[DLNAManager sharedManager] castSong:song kind:kind completion:^(NSError *error) {
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.currentItem != item) {
                return;
            }
            if (error) {
                strongSelf.lastError = error;
                [strongSelf postChange];
            }
        }];
    }
}

/// 停止当前播放（不改变 currentItem），并屏蔽随后的 Stopped 回调避免误触发自动切歌
- (void)stopActivePlayback {
    self.suppressAutoNextUntil = [[NSDate date] timeIntervalSinceReferenceDate] + 1.5;
    if (self.outputMode == KTVOutputModeLocal) {
        [[LocalPlaybackManager sharedManager] stopWithCompletion:nil];
    } else {
        DLNAManager *dlna = [DLNAManager sharedManager];
        if (dlna.currentSong && dlna.hasActiveMedia) {
            [dlna stopWithCompletion:nil];
        }
    }
}

- (void)nextSong {
    [self stopActivePlayback];
    self.currentItem = nil;
    self.lastError = nil;
    if (self.waiting.count == 0) {
        [self postChange];
        return;
    }
    KTVQueueItem *first = self.waiting[0];
    if (!first.ready) {
        // 下一首还在下载：清空当前，下载完成后自动开始
        [self postChange];
        return;
    }
    [self.waiting removeObjectAtIndex:0];
    [self startPlayingItem:first];
}

- (void)stopCurrent {
    [self stopActivePlayback];
    [self postChange];
}

- (void)replayCurrent {
    if (!self.currentItem) {
        return;
    }
    [self startPlayingItem:self.currentItem];
}

- (void)toggleKindForCurrent {
    KTVQueueItem *item = self.currentItem;
    if (!item) {
        return;
    }
    Song *song = [self songForItem:item];
    if (!song || !(song.hasVocal && song.hasInst)) {
        return;
    }
    SongFileKind next = (item.playingKind == SongFileKindInst) ? SongFileKindVocal : SongFileKindInst;
    self.prefKind = next;
    [self startPlayingItem:item];
}

- (void)togglePlayPause {
    KTVQueueItem *item = self.currentItem;
    if (!item) {
        return;
    }
    Song *song = [self songForItem:item];
    if (!song) {
        return;
    }
    __weak typeof(self) weakSelf = self;
    if (self.outputMode == KTVOutputModeLocal) {
        LocalPlaybackManager *local = [LocalPlaybackManager sharedManager];
        BOOL isCurrent = (local.currentSong != nil && local.currentSong.songId == song.songId);
        if (isCurrent && local.state == LocalPlaybackStatePlaying) {
            [local pauseWithCompletion:nil];
            return;
        }
        if (isCurrent && local.hasActiveMedia && local.state != LocalPlaybackStateError) {
            [local playWithCompletion:^(NSError *error) {
                if (error && weakSelf.currentItem == item) {
                    [weakSelf startPlayingItem:item];
                }
            }];
            return;
        }
        [self startPlayingItem:item];
    } else {
        DLNAManager *dlna = [DLNAManager sharedManager];
        BOOL isCurrent = (dlna.currentSong != nil && dlna.currentSong.songId == song.songId);
        if (isCurrent && dlna.playbackState == DLNAPlaybackStatePlaying) {
            [dlna pauseWithCompletion:nil];
            return;
        }
        if (isCurrent && dlna.hasActiveMedia) {
            [dlna playWithCompletion:^(NSError *error) {
                if (error && weakSelf.currentItem == item) {
                    [weakSelf startPlayingItem:item];
                }
            }];
            return;
        }
        [self startPlayingItem:item];
    }
}

- (void)setOutputMode:(KTVOutputMode)mode completion:(void (^)(NSError *error))completion {
    BOOL changed = (self.outputMode != mode);
    self.outputMode = mode;
    [[NSUserDefaults standardUserDefaults] setObject:@(mode) forKey:kOutputModeKey];
    [[NSUserDefaults standardUserDefaults] synchronize];

    KTVQueueItem *item = self.currentItem;
    if (!item) {
        [self postChange];
        if (completion) completion(nil);
        return;
    }
    if (!changed && !self.lastError) {
        if (completion) completion(nil);
        return;
    }
    if (mode == KTVOutputModeLocal) {
        // 切到本机播放：先停掉投屏，避免双份声音
        [[DLNAManager sharedManager] stopWithCompletion:nil];
    } else {
        [[LocalPlaybackManager sharedManager] stopWithCompletion:nil];
        if (![DLNAManager sharedManager].currentDevice) {
            [self postChange];
            [[NSNotificationCenter defaultCenter] postNotificationName:KTVOpenDevicePickerNotification object:nil];
            if (completion) completion(nil);
            return;
        }
    }
    [self startPlayingItem:item];
    if (completion) completion(nil);
}

#pragma mark - Sync from NowPlaying

- (Song *)songForCurrentItem {
    return [self songForItem:self.currentItem];
}

- (void)syncCurrentKind:(SongFileKind)kind {
    self.prefKind = kind;
    if (self.currentItem) {
        self.currentItem.playingKind = kind;
    }
    [self postChange];
}

- (void)syncOutputMode:(KTVOutputMode)mode {
    self.outputMode = mode;
    [[NSUserDefaults standardUserDefaults] setObject:@(mode) forKey:kOutputModeKey];
    [self postChange];
}

#pragma mark - Notifications

- (void)playbackStateChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self handleAutoNextIfNeeded];
        [self handleLocalErrorIfNeeded];
    });
}

/// 本机播放异步出错（如 mkv 重封装失败）时，弹出错误并给出 改用投屏 / 切歌 选项
- (void)handleLocalErrorIfNeeded {
    if (self.outputMode != KTVOutputModeLocal || !self.currentItem || self.reportedErrorForCurrent) {
        return;
    }
    LocalPlaybackManager *local = [LocalPlaybackManager sharedManager];
    if (!local.currentSong || local.currentSong.songId != self.currentItem.songId) {
        return;
    }
    if (local.state != LocalPlaybackStateError) {
        return;
    }
    self.reportedErrorForCurrent = YES;
    NSString *msg = local.lastErrorMessage.length > 0 ? local.lastErrorMessage : @"本机播放失败";
    self.lastError = [NSError errorWithDomain:@"KTVQueue" code:-1 userInfo:@{NSLocalizedDescriptionKey: msg}];
    [self postChange];
    [[NSNotificationCenter defaultCenter] postNotificationName:KTVQueuePlaybackErrorNotification object:self.lastError];
}

- (void)handleAutoNextIfNeeded {
    KTVQueueItem *item = self.currentItem;
    if (!item) {
        return;
    }
    NSTimeInterval now = [[NSDate date] timeIntervalSinceReferenceDate];
    if (now < self.suppressAutoNextUntil) {
        return;
    }
    Song *song = [self songForItem:item];
    if (!song) {
        return;
    }
    BOOL ended = NO;
    if (self.outputMode == KTVOutputModeLocal) {
        LocalPlaybackManager *local = [LocalPlaybackManager sharedManager];
        if (local.currentSong && local.currentSong.songId == song.songId
            && local.state == LocalPlaybackStateStopped
            && local.duration > 0 && local.position >= local.duration - 1.5) {
            ended = YES; // 本机自然播完（手动停止时 position=0，不会误判）
        }
    } else {
        DLNAManager *dlna = [DLNAManager sharedManager];
        if (dlna.currentSong && dlna.currentSong.songId == song.songId
            && dlna.playbackState == DLNAPlaybackStateStopped) {
            ended = YES; // 电视端播放结束（手动停止/切歌均已屏蔽）
        }
    }
    if (ended) {
        self.suppressAutoNextUntil = now + 1.5;
        [self nextSong];
    }
}

- (void)downloadDidUpdate:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self checkPendingItems];
    });
}

- (void)checkPendingItems {
    BOOL hasPending = NO;
    BOOL becameReady = NO;
    DatabaseManager *db = [DatabaseManager sharedManager];
    for (KTVQueueItem *item in self.waiting) {
        if (item.ready) {
            continue;
        }
        hasPending = YES;
        Song *song = [db songWithTitle:item.title artist:item.artist];
        if (song && (song.hasVocal || song.hasInst)) {
            item.songId = song.songId;
            [self refreshItem:item fromSong:song];
            item.ready = YES;
            becameReady = YES;
        }
    }
    if (!self.currentItem && self.waiting.count > 0 && self.waiting[0].ready) {
        [self tryAutoStart];
        return;
    }
    if (becameReady) {
        [self postChange];
        return;
    }
    if (hasPending) {
        // 下载进度更新（节流刷新「下载中 x%」）
        NSTimeInterval now = [[NSDate date] timeIntervalSinceReferenceDate];
        if (now - self.lastPendingPostTime >= 0.4) {
            self.lastPendingPostTime = now;
            [self postChange];
        }
    }
}

@end
