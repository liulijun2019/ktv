//
//  DatabaseManager.h
//  KaraokeCast
//
//  SQLite（含 FTS5 全文索引）封装。所有访问经内部串行队列线程安全。
//  表结构严格按需求文档 4.1.2。
//

#import <Foundation/Foundation.h>
#import "Song.h"

@interface DatabaseManager : NSObject

+ (instancetype)sharedManager;

/// FTS5 是否可用（系统 SQLite 未编译 FTS5 时自动降级为 LIKE 搜索）
@property (nonatomic, readonly) BOOL ftsAvailable;

/// 打开 Documents/karaoke.db 并建表（App 启动调用）
- (BOOL)open;

// —— 增删改查 ——
- (NSArray<Song *> *)allSongs;
- (Song *)songById:(NSInteger)songId;
/// 按 vocal_path / inst_path 任一匹配查找
- (Song *)songWithVocalPath:(NSString *)vocalPath instPath:(NSString *)instPath;
- (Song *)songWithTitle:(NSString *)title artist:(NSString *)artist;
/// 成功后回填 song.songId
- (BOOL)insertSong:(Song *)song;
/// 全量更新该行并同步 FTS
- (BOOL)updateSong:(Song *)song;
- (BOOL)deleteSongById:(NSInteger)songId;
- (BOOL)songExistsWithMD5:(NSString *)md5;

// —— 播放统计 ——
- (BOOL)recordPlayForSongId:(NSInteger)songId;
- (NSArray<Song *> *)recentSongsWithLimit:(NSInteger)limit;
- (NSArray<Song *> *)frequentSongsWithLimit:(NSInteger)limit;

// —— 搜索 ——
/// FTS5 全文搜索：keyword 为原始输入，内部构造 "词"* 前缀查询
- (NSArray<Song *> *)searchFTSWithKeyword:(NSString *)keyword limit:(NSInteger)limit;
/// 拼音首字母前缀匹配（按播放次数降序）
- (NSArray<Song *> *)searchPinyinPrefix:(NSString *)prefix limit:(NSInteger)limit;
/// title / artist / album LIKE 模糊匹配
- (NSArray<Song *> *)searchLikeKeyword:(NSString *)keyword limit:(NSInteger)limit;

// —— 筛选 ——
/// @[@{@"artist": @"周杰伦", @"count": @(12)}, ...]
- (NSArray<NSDictionary *> *)artistsWithCounts;
- (NSArray<Song *> *)songsByArtist:(NSString *)artist;

// —— 缓存淘汰 ——
/// 在线来源（source='online'），按最久未播放排序（从未播放的按入库时间）
- (NSArray<Song *> *)onlineSongsByLeastRecentlyPlayed;

@end
