//
//  DownloadManager.m
//  KaraokeCast
//

#import "DownloadManager.h"
#import "AppPaths.h"
#import "CacheManager.h"
#import "DatabaseManager.h"
#import "MD5Util.h"
#import "OnlineAdapters.h"
#import "OnlineSearchService.h"
#import "PinyinHelper.h"
#import "SongNameUtil.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#include <math.h>

NSString * const DownloadManagerDidUpdateNotification = @"DownloadManagerDidUpdateNotification";
NSString * const DownloadManagerBackgroundSessionIdentifier = @"com.karaoke.download";

static const NSInteger kMaxConcurrentDownloads = 2;

@interface DownloadManager () <NSURLSessionDownloadDelegate>
@property (nonatomic, strong) NSURLSession *session;
/// 入库后处理串行队列（原唱/伴唱配对下载几乎同时完成时，避免并发 finalize 产生重复歌曲）
@property (nonatomic, strong) dispatch_queue_t finalizeQueue;
/// 串行状态队列（同时作为后台会话的 delegateQueue）
@property (nonatomic, strong) NSOperationQueue *stateQueue;
@property (nonatomic, strong) NSMutableArray<DownloadItem *> *mutableItems;
@property (nonatomic, strong) NSMutableDictionary<NSString *, DownloadItem *> *itemsById;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSURLSessionTask *> *tasksByItemId;
@property (nonatomic, assign) BOOL reconciled;
@property (nonatomic, assign) NSTimeInterval lastProgressPostTime;
@end

@implementation DownloadManager

+ (instancetype)sharedManager {
    static DownloadManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[DownloadManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.stateQueue = [[NSOperationQueue alloc] init];
        self.stateQueue.maxConcurrentOperationCount = 1;
        self.stateQueue.name = @"com.karaoke.download.state";
        self.finalizeQueue = dispatch_queue_create("com.karaoke.download.finalize", DISPATCH_QUEUE_SERIAL);
        self.mutableItems = [NSMutableArray array];
        self.itemsById = [NSMutableDictionary dictionary];
        self.tasksByItemId = [NSMutableDictionary dictionary];

        [self loadQueue];

        // 1. 后台会话配置（需求文档 4.3.3）
        NSURLSessionConfiguration *config =
            [NSURLSessionConfiguration backgroundSessionConfigurationWithIdentifier:DownloadManagerBackgroundSessionIdentifier];
        config.HTTPMaximumConnectionsPerHost = 2;   // 老设备限制并发
        config.timeoutIntervalForResource = 600;
        config.sessionSendsLaunchEvents = YES;
        config.discretionary = NO;
        self.session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:self.stateQueue];

        // 2. 核对后台会话中仍然存活的任务（App 被杀后重启的场景）
        [self reconcileWithSystemTasks];
    }
    return self;
}

#pragma mark - Queue persistence

- (NSString *)queueFilePath {
    return [[AppPaths downloadsDir] stringByAppendingPathComponent:@"queue.json"];
}

- (void)loadQueue {
    NSString *path = [self queueFilePath];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) {
        return;
    }
    id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![object isKindOfClass:[NSArray class]]) {
        return;
    }
    for (NSDictionary *dict in object) {
        if (![dict isKindOfClass:[NSDictionary class]]) {
            continue;
        }
        DownloadItem *item = [DownloadItem itemWithDictionary:dict];
        if (item.itemId.length == 0 || item.song == nil) {
            continue;
        }
        // 上次退出时仍在下载的任务：先置为暂停，随后 reconcile 时若系统中仍在运行会恢复为下载中
        if (item.status == DownloadItemStatusDownloading) {
            item.status = DownloadItemStatusPaused;
            item.taskIdentifier = 0;
        } else if (item.status == DownloadItemStatusQueued) {
            item.taskIdentifier = 0;
        }
        [self.mutableItems addObject:item];
        self.itemsById[item.itemId] = item;
    }
}

/// 只能在 stateQueue 上调用
- (void)saveQueueLocked {
    NSMutableArray *array = [NSMutableArray arrayWithCapacity:self.mutableItems.count];
    for (DownloadItem *item in self.mutableItems) {
        [array addObject:[item dictionaryRepresentation]];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:array options:0 error:nil];
    if (data) {
        [data writeToFile:[self queueFilePath] atomically:YES];
    }
}

#pragma mark - Helpers (stateQueue)

- (void)runOnStateQueue:(dispatch_block_t)block {
    if (!block) {
        return;
    }
    [self.stateQueue addOperationWithBlock:block];
}

- (void)postUpdateLocked:(NSString *)itemId {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:DownloadManagerDidUpdateNotification object:itemId];
    });
}

- (DownloadItem *)itemForSongLocked:(OnlineSong *)song {
    if (!song) {
        return nil;
    }
    NSString *key = [song uniqueKey];
    for (DownloadItem *item in self.mutableItems) {
        if ([[item.song uniqueKey] isEqualToString:key]) {
            return item;
        }
    }
    return nil;
}

- (void)storeResumeData:(NSData *)resumeData forItem:(DownloadItem *)item {
    if (resumeData.length == 0 || !item) {
        return;
    }
    if ([resumeData writeToFile:item.resumeDataPath atomically:YES]) {
        item.hasResumeData = YES;
    }
}

- (NSString *)destRelativePathForItemLocked:(DownloadItem *)item {
    NSString *base = [SongNameUtil baseNameForTitle:item.song.title artist:item.song.artist];
    NSString *ext = item.fileExtension.length > 0 ? item.fileExtension : @"mp3";
    return [NSString stringWithFormat:@"%@/%@.%@", item.kindFolder ?: @"vocal", base, ext];
}

#pragma mark - Reconcile with background session

- (void)reconcileWithSystemTasks {
    [self.session getAllTasksWithCompletionHandler:^(NSArray<NSURLSessionTask *> *tasks) {
        [self runOnStateQueue:^{
            for (NSURLSessionTask *task in tasks) {
                NSString *itemId = task.taskDescription;
                DownloadItem *item = itemId.length > 0 ? self.itemsById[itemId] : nil;
                if (!item) {
                    continue;
                }
                if (task.state == NSURLSessionTaskStateRunning || task.state == NSURLSessionTaskStateSuspended) {
                    self.tasksByItemId[item.itemId] = task;
                    item.taskIdentifier = task.taskIdentifier;
                    if (item.status != DownloadItemStatusCompleted) {
                        item.status = DownloadItemStatusDownloading;
                    }
                }
                // 已完成/已取消的任务交给 delegate 回调处理
            }
            self.reconciled = YES;
            [self saveQueueLocked];
            [self startNextLocked];
            [self postUpdateLocked:nil];
        }];
    }];
}

#pragma mark - Starting tasks

/// 只能在 stateQueue 上调用
- (void)startNextLocked {
    if (!self.reconciled) {
        return;
    }
    NSInteger active = 0;
    for (DownloadItem *item in self.mutableItems) {
        if (item.status == DownloadItemStatusDownloading) {
            active++;
        }
    }
    for (DownloadItem *item in [self.mutableItems copy]) {
        if (active >= kMaxConcurrentDownloads) {
            break;
        }
        if (item.status != DownloadItemStatusQueued) {
            continue;
        }
        item.status = DownloadItemStatusDownloading;
        item.errorMessage = @"";
        active++;
        [self startItemLocked:item];
    }
}

- (void)startItemLocked:(DownloadItem *)item {
    [self postUpdateLocked:item.itemId];
    // 直链与落地路径都已解析：直接起下载任务（续传走 resumeData）
    if (item.mediaURL.length > 0 && item.destRelativePath.length > 0) {
        [self launchTaskLockedForItem:item];
        return;
    }
    id<OnlineSourceAdapter> adapter = [OnlineSearchService adapterForType:item.source.type];
    if (!adapter) {
        item.status = DownloadItemStatusFailed;
        item.errorMessage = @"不支持的音源类型，请检查 API 源设置";
        [self saveQueueLocked];
        [self postUpdateLocked:item.itemId];
        [self startNextLocked];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [adapter resolveDownloadForSong:item.song source:item.source completion:^(NSURL *mediaURL, NSString *fileExtension, NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        [strongSelf runOnStateQueue:^{
            // 解析期间可能已被暂停/删除
            if (item.status != DownloadItemStatusDownloading) {
                return;
            }
            if (error || !mediaURL) {
                item.status = DownloadItemStatusFailed;
                item.errorMessage = error.localizedDescription.length > 0 ? error.localizedDescription : @"下载地址解析失败";
                [strongSelf saveQueueLocked];
                [strongSelf postUpdateLocked:item.itemId];
                [strongSelf startNextLocked];
                return;
            }
            item.mediaURL = mediaURL.absoluteString;
            item.fileExtension = fileExtension.length > 0 ? fileExtension : @"mp3";
            item.destRelativePath = [strongSelf destRelativePathForItemLocked:item];
            item.totalBytesWritten = 0;
            item.totalBytesExpected = 0;
            [strongSelf saveQueueLocked];
            [strongSelf launchTaskLockedForItem:item];
        }];
    }];
}

- (void)launchTaskLockedForItem:(DownloadItem *)item {
    NSURLSessionDownloadTask *task = nil;
    if (item.hasResumeData) {
        NSData *resumeData = [NSData dataWithContentsOfFile:item.resumeDataPath];
        if (resumeData.length > 0) {
            task = [self.session downloadTaskWithResumeData:resumeData];
        }
        if (!task) {
            item.hasResumeData = NO;
        }
    }
    if (!task) {
        NSURL *url = [NSURL URLWithString:item.mediaURL];
        if (!url) {
            item.status = DownloadItemStatusFailed;
            item.errorMessage = @"下载地址无效";
            [self saveQueueLocked];
            [self postUpdateLocked:item.itemId];
            [self startNextLocked];
            return;
        }
        task = [self.session downloadTaskWithURL:url];
    }
    task.taskDescription = item.itemId; // 用于回调时识别
    item.taskIdentifier = task.taskIdentifier;
    self.tasksByItemId[item.itemId] = task;
    [self saveQueueLocked];
    [task resume];
    [self postUpdateLocked:item.itemId];
}

#pragma mark - Public API

- (NSArray<DownloadItem *> *)items {
    __block NSArray *copy = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [self.stateQueue addOperationWithBlock:^{
        copy = [self.mutableItems copy];
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    return copy ?: @[];
}

- (DownloadItem *)itemForSong:(OnlineSong *)song {
    __block DownloadItem *result = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [self.stateQueue addOperationWithBlock:^{
        result = [self itemForSongLocked:song];
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    return result;
}

- (DownloadItem *)enqueueSong:(OnlineSong *)song source:(APISource *)source {
    if (!song || !source) {
        return nil;
    }
    __block DownloadItem *result = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [self.stateQueue addOperationWithBlock:^{
        DownloadItem *existing = [self itemForSongLocked:song];
        if (existing) {
            if (existing.status == DownloadItemStatusFailed) {
                // 失败条目重新入队
                existing.status = DownloadItemStatusQueued;
                existing.errorMessage = @"";
                existing.totalBytesWritten = 0;
                existing.totalBytesExpected = 0;
                [self saveQueueLocked];
                [self startNextLocked];
                [self postUpdateLocked:existing.itemId];
            }
            result = existing;
        } else {
            DownloadItem *item = [[DownloadItem alloc] init];
            item.itemId = [[NSUUID UUID] UUIDString];
            item.song = song;
            item.source = [source copy];
            item.isVideo = song.isVideo;
            item.isAccompaniment = [song isAccompaniment];
            item.kindFolder = item.isAccompaniment ? @"inst" : @"vocal";
            item.status = DownloadItemStatusQueued;
            item.createdAt = [[NSDate date] timeIntervalSince1970];
            [self.mutableItems addObject:item];
            self.itemsById[item.itemId] = item;
            [self saveQueueLocked];
            [self postUpdateLocked:nil];
            [self startNextLocked];
            result = item;
        }
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    return result;
}

- (void)pauseItem:(DownloadItem *)item {
    if (!item) {
        return;
    }
    [self runOnStateQueue:^{
        if (item.status == DownloadItemStatusQueued) {
            item.status = DownloadItemStatusPaused;
            [self saveQueueLocked];
            [self postUpdateLocked:item.itemId];
        } else if (item.status == DownloadItemStatusDownloading) {
            [self cancelDownloadingTaskLocked:item];
            [self startNextLocked];
        }
    }];
}

/// 取消正在下载的任务并尝试保存 resumeData；状态置为已暂停。只能在 stateQueue 调用
- (void)cancelDownloadingTaskLocked:(DownloadItem *)item {
    item.status = DownloadItemStatusPaused;
    NSURLSessionTask *rawTask = self.tasksByItemId[item.itemId];
    // 使该任务后续的迟到回调失效
    item.taskIdentifier = 0;
    if ([rawTask isKindOfClass:[NSURLSessionDownloadTask class]]) {
        NSURLSessionDownloadTask *task = (NSURLSessionDownloadTask *)rawTask;
        __weak typeof(self) weakSelf = self;
        [task cancelByProducingResumeData:^(NSData *resumeData) {
            if (resumeData.length == 0) {
                return;
            }
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            [strongSelf runOnStateQueue:^{
                [strongSelf storeResumeData:resumeData forItem:item];
                [strongSelf saveQueueLocked];
                [strongSelf postUpdateLocked:item.itemId];
            }];
        }];
    }
    [self saveQueueLocked];
    [self postUpdateLocked:item.itemId];
}

- (void)resumeItem:(DownloadItem *)item {
    if (!item) {
        return;
    }
    [self runOnStateQueue:^{
        if (item.status == DownloadItemStatusPaused || item.status == DownloadItemStatusFailed) {
            item.status = DownloadItemStatusQueued;
            item.errorMessage = @"";
            [self saveQueueLocked];
            [self postUpdateLocked:item.itemId];
            [self startNextLocked];
        }
    }];
}

- (void)deleteItemById:(NSString *)itemId {
    if (itemId.length == 0) {
        return;
    }
    [self runOnStateQueue:^{
        DownloadItem *item = self.itemsById[itemId];
        if (item) {
            [self deleteItemLocked:item];
        }
    }];
}

- (void)deleteItem:(DownloadItem *)item {
    if (!item) {
        return;
    }
    [self runOnStateQueue:^{
        if ([self.mutableItems containsObject:item]) {
            [self deleteItemLocked:item];
        }
    }];
}

/// 只能在 stateQueue 上调用
- (void)deleteItemLocked:(DownloadItem *)item {
    NSURLSessionTask *task = self.tasksByItemId[item.itemId];
    item.taskIdentifier = 0; // 让迟到回调失效
    if (task) {
        [task cancel];
        [self.tasksByItemId removeObjectForKey:item.itemId];
    }
    [[NSFileManager defaultManager] removeItemAtPath:item.resumeDataPath error:nil];
    [self.mutableItems removeObject:item];
    [self.itemsById removeObjectForKey:item.itemId];
    [self saveQueueLocked];
    [self postUpdateLocked:nil];
    [self startNextLocked];
}

- (void)pauseAll {
    [self runOnStateQueue:^{
        // 先处理排队中的，避免取消下载后 startNext 又把任务拉起
        for (DownloadItem *item in [self.mutableItems copy]) {
            if (item.status == DownloadItemStatusQueued) {
                item.status = DownloadItemStatusPaused;
                [self postUpdateLocked:item.itemId];
            }
        }
        for (DownloadItem *item in [self.mutableItems copy]) {
            if (item.status == DownloadItemStatusDownloading) {
                [self cancelDownloadingTaskLocked:item];
            }
        }
        [self saveQueueLocked];
        [self postUpdateLocked:nil];
    }];
}

- (void)resumeAll {
    [self runOnStateQueue:^{
        BOOL changed = NO;
        for (DownloadItem *item in self.mutableItems) {
            if (item.status == DownloadItemStatusPaused || item.status == DownloadItemStatusFailed) {
                item.status = DownloadItemStatusQueued;
                item.errorMessage = @"";
                changed = YES;
            }
        }
        if (changed) {
            [self saveQueueLocked];
            [self startNextLocked];
        }
        [self postUpdateLocked:nil];
    }];
}

- (void)clearCompleted {
    [self runOnStateQueue:^{
        NSMutableArray *remaining = [NSMutableArray array];
        for (DownloadItem *item in self.mutableItems) {
            if (item.status == DownloadItemStatusCompleted) {
                [self.itemsById removeObjectForKey:item.itemId];
            } else {
                [remaining addObject:item];
            }
        }
        self.mutableItems = remaining;
        [self saveQueueLocked];
        [self postUpdateLocked:nil];
    }];
}

- (NSUInteger)activeCount {
    __block NSUInteger count = 0;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [self.stateQueue addOperationWithBlock:^{
        for (DownloadItem *item in self.mutableItems) {
            if (item.status == DownloadItemStatusDownloading) {
                count++;
            }
        }
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    return count;
}

#pragma mark - NSURLSessionDownloadDelegate

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
      didWriteData:(int64_t)bytesWritten
 totalBytesWritten:(int64_t)totalBytesWritten
totalBytesExpectedToWrite:(int64_t)totalBytesExpectedToWrite {
    DownloadItem *item = self.itemsById[downloadTask.taskDescription ?: @""];
    if (!item || item.taskIdentifier != downloadTask.taskIdentifier || item.status != DownloadItemStatusDownloading) {
        return;
    }
    item.totalBytesWritten = totalBytesWritten;
    if (totalBytesExpectedToWrite > 0) {
        item.totalBytesExpected = totalBytesExpectedToWrite;
    }
    // 进度通知节流（约 4 次/秒），避免老设备频繁刷新 UI
    NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
    if (now - self.lastProgressPostTime > 0.25) {
        self.lastProgressPostTime = now;
        [self postUpdateLocked:item.itemId];
    }
}

- (void)URLSession:(NSURLSession *)session
      downloadTask:(NSURLSessionDownloadTask *)downloadTask
didFinishDownloadingToURL:(NSURL *)location {
    // location 是系统临时文件，本方法返回后即删除 —— 必须在此处立刻移动！
    DownloadItem *item = self.itemsById[downloadTask.taskDescription ?: @""];
    // 仅拒绝已结束的条目（已完成/已失败/已删除）；App 重启后系统补发已完成任务时 item 可能还是"暂停(临时)"状态，
    // 此时也要接收并落盘，避免丢失已下载好的文件。
    if (!item || item.status == DownloadItemStatusCompleted || item.status == DownloadItemStatusFailed) {
        return;
    }
    // 已存在另一个更新的任务在下载（说明这是被替换的旧任务）：丢弃
    if (item.taskIdentifier != 0 && item.taskIdentifier != downloadTask.taskIdentifier) {
        return;
    }
    item.taskIdentifier = downloadTask.taskIdentifier;
    NSHTTPURLResponse *http = [downloadTask.response isKindOfClass:[NSHTTPURLResponse class]] ? (NSHTTPURLResponse *)downloadTask.response : nil;
    NSInteger status = http ? http.statusCode : 200;
    NSString *contentType = [[http allHeaderFields][@"Content-Type"] description] ?: @"";
    if (status < 200 || status >= 300) {
        item.status = DownloadItemStatusFailed;
        item.errorMessage = (status == 404 || status == 403)
            ? @"资源不可用（可能受版权保护或需要付费）"
            : [NSString stringWithFormat:@"服务器返回 %ld", (long)status];
        return;
    }
    if ([contentType.lowercaseString rangeOfString:@"text/html"].location != NSNotFound) {
        item.status = DownloadItemStatusFailed;
        item.errorMessage = @"资源不可用（可能受版权保护或需要付费）";
        return;
    }
    if (item.destRelativePath.length == 0) {
        if (item.fileExtension.length == 0) {
            item.fileExtension = @"mp3";
        }
        item.destRelativePath = [self destRelativePathForItemLocked:item];
    }
    NSString *destAbs = [AppPaths absolutePathForRelative:item.destRelativePath];
    NSString *destDir = [destAbs stringByDeletingLastPathComponent];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:destDir withIntermediateDirectories:YES attributes:nil error:nil];
    [fm removeItemAtPath:destAbs error:nil];
    NSError *moveError = nil;
    BOOL moved = [fm moveItemAtURL:location toURL:[NSURL fileURLWithPath:destAbs] error:&moveError];
    if (!moved) {
        moved = [fm copyItemAtURL:location toURL:[NSURL fileURLWithPath:destAbs] error:&moveError];
    }
    if (!moved) {
        item.status = DownloadItemStatusFailed;
        item.errorMessage = [NSString stringWithFormat:@"保存文件失败：%@", moveError.localizedDescription ?: @"未知错误"];
        return;
    }
    NSDictionary *attrs = [fm attributesOfItemAtPath:destAbs error:nil];
    item.totalBytesWritten = [attrs[NSFileSize] longLongValue];
    if (item.totalBytesExpected <= 0) {
        item.totalBytesExpected = item.totalBytesWritten;
    }
    item.status = DownloadItemStatusCompleted;
    item.errorMessage = @"";
    item.hasResumeData = NO;
    [fm removeItemAtPath:item.resumeDataPath error:nil];
    [self saveQueueLocked];
    [self postUpdateLocked:item.itemId];

    // 后处理放到串行后台队列：MD5 → SQLite 入库 → FTS → 歌词/封面 → LRU 检查
    DownloadItem *finished = item;
    dispatch_async(self.finalizeQueue, ^{
        [self finalizeItem:finished];
    });
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    DownloadItem *item = self.itemsById[task.taskDescription ?: @""];
    if (!item) {
        [self startNextLocked];
        return;
    }
    BOOL isCurrent = (item.taskIdentifier == task.taskIdentifier);
    if (isCurrent) {
        [self.tasksByItemId removeObjectForKey:item.itemId];
    }
    if (error) {
        if (isCurrent && item.status == DownloadItemStatusDownloading) {
            NSData *resumeData = error.userInfo[NSURLSessionDownloadTaskResumeData];
            if (error.code == NSURLErrorCancelled) {
                // 取消：状态由暂停/删除流程设置，这里仅清理
                item.taskIdentifier = 0;
            } else if (resumeData.length > 0) {
                // 网络中断等可恢复错误：保存 resumeData，置为已暂停（可点「继续」断点续传）
                [self storeResumeData:resumeData forItem:item];
                item.status = DownloadItemStatusPaused;
                item.errorMessage = @"";
                item.taskIdentifier = 0;
            } else {
                item.status = DownloadItemStatusFailed;
                item.errorMessage = [self messageForError:error];
                item.taskIdentifier = 0;
            }
            [self saveQueueLocked];
            [self postUpdateLocked:item.itemId];
        }
    } else if (isCurrent) {
        if (item.status == DownloadItemStatusDownloading) {
            // didFinish 未成功处理（如文件移动失败之外的异常）
            item.status = DownloadItemStatusFailed;
            item.errorMessage = @"下载未完成";
        }
        item.taskIdentifier = 0;
        [self saveQueueLocked];
        [self postUpdateLocked:item.itemId];
    }
    [self startNextLocked];
}

- (void)URLSessionDidFinishEventsForBackgroundURLSession:(NSURLSession *)session {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.backgroundCompletionHandler) {
            void (^handler)(void) = self.backgroundCompletionHandler;
            self.backgroundCompletionHandler = nil;
            handler();
        }
    });
}

- (NSString *)messageForError:(NSError *)error {
    switch (error.code) {
        case NSURLErrorNotConnectedToInternet:
            return @"无网络连接";
        case NSURLErrorTimedOut:
            return @"请求超时";
        case NSURLErrorNetworkConnectionLost:
            return @"网络连接中断";
        case NSURLErrorCannotFindHost:
        case NSURLErrorCannotConnectToHost:
        case NSURLErrorDNSLookupFailed:
            return @"无法连接服务器";
        case NSURLErrorUnsupportedURL:
        case NSURLErrorBadURL:
            return @"下载地址无效";
        default:
            return error.localizedDescription.length > 0 ? error.localizedDescription : @"下载失败";
    }
}

#pragma mark - Post-processing (background queue)

- (void)finalizeItem:(DownloadItem *)item {
    @autoreleasepool {
        NSString *rel = item.destRelativePath ?: @"";
        NSString *absPath = [AppPaths absolutePathForRelative:rel];
        NSFileManager *fm = [NSFileManager defaultManager];
        if (rel.length == 0 || ![fm fileExistsAtPath:absPath]) {
            return;
        }
        DatabaseManager *db = [DatabaseManager sharedManager];
        BOOL isInst = [item.kindFolder isEqualToString:@"inst"];
        NSString *fileName = [absPath lastPathComponent];
        NSString *base = [fileName stringByDeletingPathExtension];
        NSString *title = [SongNameUtil titleFromBaseName:base];
        NSString *artist = [SongNameUtil artistFromBaseName:base];

        // 先按路径匹配，再按 歌名+歌手 匹配（与原唱/伴奏双文件配对）
        Song *song = [db songWithVocalPath:(isInst ? nil : rel) instPath:(isInst ? rel : nil)];
        if (!song) {
            song = [db songWithTitle:title artist:artist];
        }
        BOOL isNew = (song == nil);
        if (isNew) {
            song = [[Song alloc] init];
            song.title = title;
            song.artist = artist;
            song.album = item.isVideo ? @"" : (item.song.album ?: @"");
            song.source = SongSourceOnline;
            song.playCount = 0;
            song.createdAt = [NSDate date];
        }
        if (isInst) {
            song.instPath = rel;
        } else {
            song.vocalPath = rel;
        }
        if (song.title.length == 0) song.title = title;
        if (song.artist.length == 0) song.artist = artist;
        song.pinyinAbbr = [PinyinHelper pinyinAbbreviationForString:[NSString stringWithFormat:@"%@ %@", song.title ?: @"", song.artist ?: @""]];
        if (song.duration <= 0) {
            if (item.song.duration > 0) {
                song.duration = item.song.duration;
            } else {
                song.duration = [self durationForPath:absPath];
            }
        }
        NSString *lrcRel = [NSString stringWithFormat:@"lrc/%@.lrc", base];
        if ([fm fileExistsAtPath:[AppPaths absolutePathForRelative:lrcRel]]) {
            song.lrcPath = lrcRel;
        }
        [self refreshPrimaryFieldsForSong:song];

        BOOL saved = isNew ? [db insertSong:song] : [db updateSong:song];
        if (!saved) {
            NSLog(@"[Download] 入库失败: %@", rel);
            return;
        }
        [[CacheManager sharedManager] clearCorruptedFlag:song.songId];

        // 歌词（失败不影响已完成状态）
        if (![fm fileExistsAtPath:[AppPaths absolutePathForRelative:lrcRel]]) {
            [self fetchAndStoreLyricsForItem:item base:base songId:song.songId];
        }
        // 封面
        if (song.coverPath.length == 0 && item.song.coverURL.length > 0) {
            [self fetchAndStoreCoverForItem:item base:base songId:song.songId];
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:LibraryDidChangeNotification object:nil];
        });

        // 缓存上限：按 LRU 淘汰最久未播放的在线歌曲（不会淘汰刚下载的这一首）
        [[CacheManager sharedManager] enforceLimit];
    }
}

- (void)refreshPrimaryFieldsForSong:(Song *)song {
    NSFileManager *fm = [NSFileManager defaultManager];
    long long size = 0;
    for (NSString *abs in @[song.absoluteVocalPath ?: @"", song.absoluteInstPath ?: @""]) {
        if (abs.length == 0) {
            continue;
        }
        NSDictionary *attrs = [fm attributesOfItemAtPath:abs error:nil];
        if (attrs) {
            size += [attrs[NSFileSize] longLongValue];
        }
    }
    song.fileSize = size;
    NSString *primaryRel = song.vocalPath.length > 0 ? song.vocalPath : song.instPath;
    if (primaryRel.length > 0) {
        NSString *md5 = [MD5Util md5OfFileAtPath:[AppPaths absolutePathForRelative:primaryRel]];
        if (md5.length > 0) {
            song.fileMd5 = md5;
        }
    }
}

- (NSTimeInterval)durationForPath:(NSString *)absPath {
    if (absPath.length == 0) {
        return 0;
    }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:absPath]
                                            options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @NO}];
    CMTime duration = asset.duration;
    if (!CMTIME_IS_VALID(duration)) {
        return 0;
    }
    double seconds = CMTimeGetSeconds(duration);
    if (isnan(seconds) || isinf(seconds) || seconds <= 0 || seconds > 24 * 3600) {
        return 0;
    }
    return seconds;
}

- (void)fetchAndStoreLyricsForItem:(DownloadItem *)item base:(NSString *)base songId:(NSInteger)songId {
    if (item.source.lyricURL.length == 0) {
        return;
    }
    id<OnlineSourceAdapter> adapter = [OnlineSearchService adapterForType:item.source.type];
    if (!adapter) {
        return;
    }
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block NSString *lrcText = nil;
    [adapter fetchLyricsForSong:item.song source:item.source completion:^(NSString *text, NSError *error) {
        lrcText = text;
        dispatch_semaphore_signal(sem);
    }];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)));
    NSString *trimmed = [lrcText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        return;
    }
    NSString *lrcRel = [NSString stringWithFormat:@"lrc/%@.lrc", base];
    NSString *lrcAbs = [AppPaths absolutePathForRelative:lrcRel];
    if (![trimmed writeToFile:lrcAbs atomically:YES encoding:NSUTF8StringEncoding error:nil]) {
        return;
    }
    Song *song = [[DatabaseManager sharedManager] songById:songId];
    if (song && ![song.lrcPath isEqualToString:lrcRel]) {
        song.lrcPath = lrcRel;
        [[DatabaseManager sharedManager] updateSong:song];
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:LibraryDidChangeNotification object:nil];
        });
    }
}

- (void)fetchAndStoreCoverForItem:(DownloadItem *)item base:(NSString *)base songId:(NSInteger)songId {
    NSString *urlString = item.song.coverURL;
    if (urlString.length == 0) {
        return;
    }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block NSData *imageData = nil;
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (!error && data.length > 16 && data.length < 5 * 1024 * 1024) {
            imageData = data;
        }
        dispatch_semaphore_signal(sem);
    }];
    [task resume];
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12 * NSEC_PER_SEC)));
    if (imageData.length < 16) {
        return;
    }
    const unsigned char *b = imageData.bytes;
    NSString *ext = nil;
    if (b[0] == 0xFF && b[1] == 0xD8) {
        ext = @"jpg";
    } else if (b[0] == 0x89 && b[1] == 0x50) {
        ext = @"png";
    }
    if (!ext) {
        return;
    }
    NSString *coverRel = [NSString stringWithFormat:@"covers/%@.%@", base, ext];
    NSString *coverAbs = [AppPaths absolutePathForRelative:coverRel];
    if (![imageData writeToFile:coverAbs atomically:YES]) {
        return;
    }
    Song *song = [[DatabaseManager sharedManager] songById:songId];
    if (song && ![song.coverPath isEqualToString:coverRel]) {
        song.coverPath = coverRel;
        [[DatabaseManager sharedManager] updateSong:song];
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:LibraryDidChangeNotification object:nil];
        });
    }
}

@end
