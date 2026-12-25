//
//  SongPairDownloader.h
//  KaraokeCast
//
//  一键下载「原唱 + 伴唱」视频：
//  用酷狗 MV 源自动搜索原唱 MV 与伴奏视频，分别落入 vocal/ 与 inst/，
//  两边使用同一基础名（歌手 - 歌名），下载完成后在曲库自动配对成一首歌。
//

#import <Foundation/Foundation.h>
#import "Song.h"

typedef NS_OPTIONS(NSUInteger, SongPairPart) {
    SongPairPartVocal = 1 << 0, // 原唱
    SongPairPartInst  = 1 << 1, // 伴唱（伴奏 / 卡拉OK视频）
    SongPairPartAll   = SongPairPartVocal | SongPairPartInst,
};

/// queuedCount：新加入下载队列的任务数（0 表示没有新任务）
/// message：给用户看的结果说明（可直接展示）
typedef void (^SongPairDownloadCompletion)(NSUInteger queuedCount, NSString *message);

@interface SongPairDownloader : NSObject

+ (instancetype)sharedDownloader;

/// 按歌名 / 歌手搜索并下载视频。completion 在主线程回调。
/// 本地曲库已有某个音轨、或下载队列里已有对应任务时，自动跳过已存在的部分。
- (void)downloadTitle:(NSString *)title
               artist:(NSString *)artist
                 parts:(SongPairPart)parts
            completion:(SongPairDownloadCompletion)completion;

/// 为本地曲库中的一首歌补齐缺失的视频（只下载缺少的原唱 / 伴唱）。
- (void)downloadMissingPartsForSong:(Song *)song completion:(SongPairDownloadCompletion)completion;

@end
