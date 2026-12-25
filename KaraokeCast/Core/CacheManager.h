//
//  CacheManager.h
//  KaraokeCast
//
//  缓存管理（需求文档 4.1.4）：
//    总容量上限默认 2GB（可调 512MB/1GB/2GB/无限制），LRU 按 last_played_at 淘汰，
//    完整性校验后的"损坏"标记，剩余空间 < 500MB 预警。
//

#import <Foundation/Foundation.h>
#import "Song.h"

extern NSString * const CacheManagerLowSpaceNotification;  // 剩余空间 < 500MB
extern NSString * const CacheManagerDidEvictNotification;  // 执行了 LRU 淘汰
extern NSString * const LibraryDidChangeNotification;      // 曲库数据变化（增删、扫描完成）

@interface CacheManager : NSObject

+ (instancetype)sharedManager;

+ (long long)freeSpaceBytes;
+ (BOOL)isLowSpace;                       // 剩余空间 < 500MB

+ (NSArray<NSNumber *> *)limitOptions;    // 512MB / 1GB / 2GB / 0(无限制)
+ (NSString *)displayNameForLimit:(long long)limitBytes;

/// 总容量上限，0 表示无限制。默认 2GB，持久化到 NSUserDefaults。
@property (nonatomic, assign) long long cacheLimitBytes;

/// 实时统计 Documents/{vocal,inst,lrc,covers} 占用
- (long long)currentCacheUsageBytes;

/// 超过上限时按最久未播放优先删除在线下载的歌曲（不动本地导入的歌曲）。
/// 返回被淘汰的歌曲数量。
- (NSUInteger)enforceLimit;

/// —— 完整性校验标记（内存 + NSUserDefaults 持久化）——
- (void)markSongCorrupted:(NSInteger)songId;
- (void)clearCorruptedFlag:(NSInteger)songId;
- (BOOL)isSongCorrupted:(NSInteger)songId;

@end
