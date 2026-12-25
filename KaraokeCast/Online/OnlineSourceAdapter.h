//
//  OnlineSourceAdapter.h
//  KaraokeCast
//
//  在线源适配器协议：每个 type 对应一个解析器。
//  新增平台时：实现本协议 → 在 OnlineSearchService 的 adapterForType: 中注册。
//

#import <Foundation/Foundation.h>
#import "OnlineSong.h"
#import "APISource.h"

typedef void (^OnlineSearchCallback)(NSArray<OnlineSong *> *songs, NSError *error);
/// mediaURL: 媒体直链；fileExtension: mp3/mp4/mkv...
typedef void (^OnlineResolveCallback)(NSURL *mediaURL, NSString *fileExtension, NSError *error);
typedef void (^OnlineLyricCallback)(NSString *lrcText, NSError *error);

static inline NSError *OnlineMakeError(NSString *message) {
    return [NSError errorWithDomain:@"KaraokeCastOnline" code:-1
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"未知错误"}];
}

@protocol OnlineSourceAdapter <NSObject>

/// 搜索；completion 在主线程回调
- (NSURLSessionDataTask *)searchKeyword:(NSString *)keyword
                                   page:(NSInteger)page
                                  count:(NSInteger)count
                                 source:(APISource *)source
                             completion:(OnlineSearchCallback)completion;

/// 解析可下载的媒体直链；completion 在主线程回调
- (void)resolveDownloadForSong:(OnlineSong *)song
                        source:(APISource *)source
                    completion:(OnlineResolveCallback)completion;

/// 拉取歌词并转换为 LRC 文本；没有歌词时回调 (nil, nil)；completion 在主线程回调
- (void)fetchLyricsForSong:(OnlineSong *)song
                    source:(APISource *)source
                completion:(OnlineLyricCallback)completion;

@end
