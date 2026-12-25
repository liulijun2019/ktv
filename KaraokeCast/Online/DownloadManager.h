//
//  DownloadManager.h
//  KaraokeCast
//
//  在线下载（需求文档 4.3.3 / 4.3.4）：
//  - NSURLSession background + NSURLSessionDownloadTask（铁律三：绝不用 DataTask 下媒体）
//  - 最大并发 2；队列持久化（JSON），App 被杀后重启可恢复/续传
//  - didFinishDownloadingToURL 内立刻 move 到 Documents/vocal 或 Documents/inst
//  - 完成后自动：MD5 计算 → SQLite 入库 → FTS 更新 → 拉取歌词/封面 → 缓存 LRU 检查
//

#import <Foundation/Foundation.h>
#import "DownloadItem.h"

extern NSString * const DownloadManagerDidUpdateNotification; // object: itemId；nil 表示列表级变化
extern NSString * const DownloadManagerBackgroundSessionIdentifier;

@interface DownloadManager : NSObject

+ (instancetype)sharedManager;

/// 由 AppDelegate 设置：系统在后台下载全部结束后回调，用于调用 completionHandler
@property (nonatomic, copy) void (^backgroundCompletionHandler)(void);

/// 当前下载列表快照（按入队顺序）
- (NSArray<DownloadItem *> *)items;
/// 查找在线歌曲对应的下载条目（同源 + 同 remoteId）
- (DownloadItem *)itemForSong:(OnlineSong *)song;

/// 入队下载（主线程调用）。已存在同曲目条目时直接返回已有条目。
- (DownloadItem *)enqueueSong:(OnlineSong *)song source:(APISource *)source;

- (void)pauseItem:(DownloadItem *)item;
- (void)resumeItem:(DownloadItem *)item;
/// 删除条目：下载中的会取消任务；已完成的仅从列表移除（文件保留在曲库）
- (void)deleteItem:(DownloadItem *)item;
- (void)deleteItemById:(NSString *)itemId;

- (void)pauseAll;
- (void)resumeAll;
- (void)clearCompleted;
- (NSUInteger)activeCount;

@end
