//
//  KugouMVAdapter.m
//  KaraokeCast
//
//  酷狗 MV（视频）适配器：
//    搜索  http://mvsearch.kugou.com/mv_search  → data.lists[]
//    地址  http://m.kugou.com/app/i/mv.php?cmd=100&hash={MvHash} → mvdata.hd/sd.downurl
//  返回 mp4/mkv 视频直链；歌词由电视端 MV 自带字幕，不额外拉取。
//

#import "OnlineSourceAdapter.h"
#import "OnlineAdapters.h"
#import "NetworkUtils.h"

static NSString * const kKugouUserAgent =
    @"Mozilla/5.0 (iPad; CPU OS 12_5_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1 Mobile/15E148 Safari/604.1";

@interface KugouMVAdapter : NSObject <OnlineSourceAdapter>
@end

@implementation KugouMVAdapter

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
            completion(nil, OnlineMakeError(@"酷狗MV搜索地址无效，请检查 API 源设置"));
        });
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12];
    [request setValue:kKugouUserAgent forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"http://m.kugou.com/" forHTTPHeaderField:@"Referer"];

    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, OnlineMakeError([NSString stringWithFormat:@"酷狗MV搜索失败：%@", error.localizedDescription]));
            });
            return;
        }
        id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
        NSArray *lists = nil;
        if ([object isKindOfClass:[NSDictionary class]]) {
            id dataObj = object[@"data"];
            if ([dataObj isKindOfClass:[NSDictionary class]]) {
                lists = dataObj[@"lists"];
            }
        }
        if (![lists isKindOfClass:[NSArray class]]) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, OnlineMakeError(@"酷狗MV返回数据解析失败"));
            });
            return;
        }
        NSMutableArray<OnlineSong *> *songs = [NSMutableArray array];
        for (NSDictionary *item in lists) {
            @autoreleasepool {
                if (![item isKindOfClass:[NSDictionary class]]) {
                    continue;
                }
                // 跳过短视频片段
                if (item[@"Isshort"] && [item[@"Isshort"] intValue] == 1) {
                    continue;
                }
                NSString *mvId = [item[@"MvID"] description] ?: @"";
                NSString *hash = [item[@"MvHash"] description] ?: @"";
                NSString *title = [item[@"MvName"] description] ?: @"";
                if (mvId.length == 0 || hash.length == 0 || title.length == 0 || [mvId isEqualToString:@"0"]) {
                    continue;
                }
                OnlineSong *song = [[OnlineSong alloc] init];
                song.remoteId = mvId;
                song.extraHash = hash;
                song.title = title;
                song.artist = [item[@"SingerName"] description] ?: @"";
                song.album = [item[@"MvHashMark"] description] ?: @""; // 清晰度标记（标清/高清/1080P）放专辑位展示
                song.duration = [item[@"Duration"] doubleValue];
                NSString *pic = [item[@"Pic"] description] ?: @"";
                if (pic.length >= 12) {
                    NSString *dateDir = [pic substringToIndex:8];
                    song.coverURL = [NSString stringWithFormat:@"http://imge.kugou.com/mvhdpic/480/%@/%@", dateDir, pic];
                }
                song.sourceId = source.sourceId;
                song.sourceName = source.name;
                song.sourceType = source.type;
                song.isVideo = YES;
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
    NSDictionary *values = @{
                             @"hash": song.extraHash ?: @"",
                             @"id": song.remoteId ?: @"",
                             @"keyword": [NetworkUtils urlEncode:song.title ?: @""],
                             };
    NSString *urlString = [APISource expandTemplate:source.downloadURL placeholders:values];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url || song.extraHash.length == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil, nil, OnlineMakeError(@"酷狗MV地址模板无效或缺少 hash，请检查 API 源设置"));
        });
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12];
    [request setValue:kKugouUserAgent forHTTPHeaderField:@"User-Agent"];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSString *mediaURLString = nil;
        NSString *failure = nil;
        if (error) {
            failure = [NSString stringWithFormat:@"酷狗MV地址解析失败：%@", error.localizedDescription];
        } else {
            id object = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSDictionary *mvdata = [object isKindOfClass:[NSDictionary class]] ? object[@"mvdata"] : nil;
            if ([mvdata isKindOfClass:[NSDictionary class]]) {
                // 清晰度优先级：rq（超高清）→ sq（超清）→ hd（高清）→ sd（标清）→ flv
                // 优先选最高清晰度；超过 500MB 的老设备上限时先记下，找不到更小的再退回用它
                NSArray<NSString *> *qualityKeys = @[@"rq", @"sq", @"hd", @"sd", @"flv"];
                NSDictionary *oversizeFallback = nil;
                for (NSString *key in qualityKeys) {
                    id qualityObj = mvdata[key];
                    if (![qualityObj isKindOfClass:[NSDictionary class]]) {
                        continue;
                    }
                    NSDictionary *quality = (NSDictionary *)qualityObj;
                    NSString *candidate = [self firstURLInQuality:quality];
                    if (candidate.length == 0) {
                        continue;
                    }
                    long long size = [quality[@"filesize"] longLongValue];
                    if (size >= 500LL * 1024 * 1024) {
                        if (!oversizeFallback) {
                            oversizeFallback = quality;
                        }
                        continue;
                    }
                    mediaURLString = candidate;
                    break;
                }
                if (mediaURLString.length == 0 && oversizeFallback) {
                    mediaURLString = [self firstURLInQuality:oversizeFallback];
                }
            }
            if (mediaURLString.length == 0) {
                failure = [object isKindOfClass:[NSDictionary class]] && [object[@"error"] description].length > 0 ? [object[@"error"] description] : @"该视频暂无可用地址（可能受版权限制）";
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (mediaURLString.length > 0) {
                NSURL *mediaURL = [NSURL URLWithString:mediaURLString];
                NSString *ext = [[mediaURL pathExtension] lowercaseString];
                if (ext.length == 0 || ext.length > 5) {
                    ext = @"mp4";
                }
                completion(mediaURL, ext, nil);
            } else {
                completion(nil, nil, OnlineMakeError(failure ?: @"酷狗MV地址解析失败"));
            }
        });
    }];
    [task resume];
}

- (NSString *)firstURLInQuality:(NSDictionary *)quality {
    NSString *down = [quality[@"downurl"] description] ?: @"";
    if ([down hasPrefix:@"http"]) {
        return down;
    }
    id backups = quality[@"backupdownurl"];
    if ([backups isKindOfClass:[NSArray class]]) {
        for (id u in backups) {
            if ([u isKindOfClass:[NSString class]] && [u hasPrefix:@"http"]) {
                return u;
            }
        }
    }
    return nil;
}

- (void)fetchLyricsForSong:(OnlineSong *)song source:(APISource *)source completion:(OnlineLyricCallback)completion {
    // MV 歌词字幕由电视端直接渲染视频内容，不额外拉取
    dispatch_async(dispatch_get_main_queue(), ^{
        completion(nil, nil);
    });
}

@end

id<OnlineSourceAdapter> KCKugouMVAdapterCreate(void) {
    return [[KugouMVAdapter alloc] init];
}
