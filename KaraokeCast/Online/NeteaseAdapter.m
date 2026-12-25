//
//  NeteaseAdapter.m
//  KaraokeCast
//
//  网易云音乐（音频）适配器：
//    搜索  https://music.163.com/api/search/get/web?s={keyword}&type=1&offset={offset}&limit={count}
//    下载  https://music.163.com/song/media/outer/url?id={id}.mp3 （302 跳转到真实音频；VIP/版权受限会 404）
//    歌词  https://music.163.com/api/song/lyric?id={id}&lv=1&kv=1&tv=-1
//

#import "OnlineSourceAdapter.h"
#import "OnlineAdapters.h"
#import "NetworkUtils.h"
#import "SongNameUtil.h"

static NSString * const kNeteaseUserAgent =
    @"Mozilla/5.0 (iPad; CPU OS 12_5_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1 Mobile/15E148 Safari/604.1";

@interface NeteaseAdapter : NSObject <OnlineSourceAdapter>
@end

@implementation NeteaseAdapter

- (void)applyCommonHeaders:(NSMutableURLRequest *)request {
    [request setValue:kNeteaseUserAgent forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"https://music.163.com/" forHTTPHeaderField:@"Referer"];
}

- (NSURLSessionDataTask *)searchKeyword:(NSString *)keyword page:(NSInteger)page count:(NSInteger)count source:(APISource *)source completion:(OnlineSearchCallback)completion {
    NSInteger safePage = page > 0 ? page : 1;
    NSInteger safeCount = count > 0 ? count : 20;
    NSDictionary *values = @{
                             @"keyword": [NetworkUtils urlEncode:keyword ?: @""],
                             @"count": [NSString stringWithFormat:@"%ld", (long)safeCount],
                             @"page": [NSString stringWithFormat:@"%ld", (long)safePage],
                             @"offset": [NSString stringWithFormat:@"%ld", (long)((safePage - 1) * safeCount)],
                             };
    NSString *urlString = [APISource expandTemplate:source.searchURL placeholders:values];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil, OnlineMakeError(@"网易云搜索地址无效，请检查 API 源设置"));
        });
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12];
    [self applyCommonHeaders:request];

    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, OnlineMakeError([NSString stringWithFormat:@"网易云搜索失败：%@", error.localizedDescription]));
            });
            return;
        }
        id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        if (![object isKindOfClass:[NSDictionary class]]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, OnlineMakeError(@"网易云返回数据解析失败"));
            });
            return;
        }
        NSDictionary *result = [object[@"result"] isKindOfClass:[NSDictionary class]] ? object[@"result"] : nil;
        NSArray *rawSongs = [result[@"songs"] isKindOfClass:[NSArray class]] ? result[@"songs"] : @[];
        NSMutableArray<OnlineSong *> *songs = [NSMutableArray array];
        for (NSDictionary *item in rawSongs) {
            @autoreleasepool {
                if (![item isKindOfClass:[NSDictionary class]]) {
                    continue;
                }
                NSString *sid = [item[@"id"] description] ?: @"";
                NSString *title = [item[@"name"] description] ?: @"";
                if (sid.length == 0 || title.length == 0 || [sid isEqualToString:@"0"]) {
                    continue;
                }
                OnlineSong *song = [[OnlineSong alloc] init];
                song.remoteId = sid;
                song.title = [SongNameUtil decodeHTMLEntities:title];
                // artists 数组
                NSArray *artists = [item[@"artists"] isKindOfClass:[NSArray class]] ? item[@"artists"] : @[];
                NSMutableArray *names = [NSMutableArray array];
                for (NSDictionary *artist in artists) {
                    if ([artist isKindOfClass:[NSDictionary class]]) {
                        NSString *name = [artist[@"name"] description] ?: @"";
                        if (name.length > 0) {
                            [names addObject:name];
                        }
                    }
                }
                song.artist = [names componentsJoinedByString:@"/"];
                // album
                NSDictionary *album = [item[@"album"] isKindOfClass:[NSDictionary class]] ? item[@"album"] : nil;
                song.album = [album[@"name"] description] ?: @"";
                NSString *pic = [album[@"picUrl"] description] ?: @"";
                if ([pic hasPrefix:@"http://"]) {
                    pic = [@"https://" stringByAppendingString:[pic substringFromIndex:7]];
                }
                song.coverURL = pic;
                song.duration = [item[@"duration"] doubleValue] / 1000.0;
                song.sourceId = source.sourceId;
                song.sourceName = source.name;
                song.sourceType = source.type;
                song.isVideo = NO;
                song.audioURL = [APISource expandTemplate:source.downloadURL placeholders:@{@"id": sid}];
                if (source.lyricURL.length > 0) {
                    song.lyricURL = [APISource expandTemplate:source.lyricURL placeholders:@{@"id": sid}];
                }
                [songs addObject:song];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(songs, nil);
        });
    }];
    [task resume];
    return task;
}

- (void)resolveDownloadForSong:(OnlineSong *)song source:(APISource *)source completion:(OnlineResolveCallback)completion {
    NSString *urlString = song.audioURL.length > 0
        ? song.audioURL
        : [APISource expandTemplate:source.downloadURL placeholders:@{@"id": song.remoteId ?: @""}];
    NSURL *mediaURL = [NSURL URLWithString:urlString];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (mediaURL) {
            // 外链地址固定以 .mp3 结尾，服务器 302 到真实音频
            completion(mediaURL, @"mp3", nil);
        } else {
            completion(nil, nil, OnlineMakeError(@"网易云下载地址无效，请检查 API 源设置"));
        }
    });
}

- (void)fetchLyricsForSong:(OnlineSong *)song source:(APISource *)source completion:(OnlineLyricCallback)completion {
    if (source.lyricURL.length == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil, nil);
        });
        return;
    }
    NSString *urlString = [APISource expandTemplate:source.lyricURL placeholders:@{@"id": song.remoteId ?: @""}];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil, nil);
        });
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    [self applyCommonHeaders:request];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSString *lrcText = nil;
        if (!error && data.length > 0) {
            id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([object isKindOfClass:[NSDictionary class]]) {
                NSDictionary *lrc = [object[@"lrc"] isKindOfClass:[NSDictionary class]] ? object[@"lrc"] : nil;
                NSString *lyric = [lrc[@"lyric"] description] ?: @"";
                if (lyric.length > 0) {
                    lrcText = lyric;
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(lrcText, nil);
        });
    }];
    [task resume];
}

@end

id<OnlineSourceAdapter> KCNeteaseAdapterCreate(void) {
    return [[NeteaseAdapter alloc] init];
}
