//
//  KuwoAdapter.m
//  KaraokeCast
//
//  酷我音乐（音频）适配器。接口为公开网页端接口的第三方整理版本，随时可能失效，
//  失效时可在「设置 → API 源管理」中修改 URL 模板或停用。
//

#import "OnlineSourceAdapter.h"
#import "OnlineAdapters.h"
#import "NetworkUtils.h"
#import "SongNameUtil.h"
#import <CoreFoundation/CoreFoundation.h>

static NSString * const kKuwoUserAgent =
    @"Mozilla/5.0 (iPad; CPU OS 12_5_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1 Mobile/15E148 Safari/604.1";

#pragma mark - 伪 JSON 解析（酷我 r.s 返回单引号、无引号键的类 JSON 文本）

static NSString *kuwoDecodeValue(NSString *raw) {
    if (raw.length == 0) {
        return @"";
    }
    NSMutableString *s = [raw mutableCopy];
    [s replaceOccurrencesOfString:@"\\\\u" withString:@"\\u" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"\\/" withString:@"/" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"\\'" withString:@"'" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"\\\"" withString:@"\"" options:0 range:NSMakeRange(0, s.length)];
    // \uXXXX
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"\\\\u([0-9a-fA-F]{4})" options:0 error:nil];
    NSArray *matches = [regex matchesInString:s options:0 range:NSMakeRange(0, s.length)];
    for (NSInteger i = (NSInteger)matches.count - 1; i >= 0; i--) {
        NSTextCheckingResult *m = matches[i];
        NSString *hex = [s substringWithRange:[m rangeAtIndex:1]];
        unsigned int code = 0;
        [[NSScanner scannerWithString:hex] scanHexInt:&code];
        if (code > 0 && code <= 0xFFFF) {
            NSString *ch = [NSString stringWithFormat:@"%C", (unichar)code];
            [s replaceCharactersInRange:m.range withString:ch];
        }
    }
    // 去掉残留的转义反斜杠（如 "周杰伦\\&五月天"）
    NSRegularExpression *slashAmp = [NSRegularExpression regularExpressionWithPattern:@"\\\\+&" options:0 error:nil];
    [slashAmp replaceMatchesInString:s options:0 range:NSMakeRange(0, s.length) withTemplate:@"&"];
    return [SongNameUtil decodeHTMLEntities:s];
}

/// 解析单个对象文本（含首尾花括号），只取顶层键值，嵌套对象/数组跳过
static NSDictionary *kuwoParseObject(NSString *obj) {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    NSUInteger len = obj.length;
    NSUInteger i = 1; // 跳过 '{'
    while (i < len) {
        unichar c = [obj characterAtIndex:i];
        if (c == ' ' || c == ',' || c == '\n' || c == '\r' || c == '\t') {
            i++;
            continue;
        }
        if (c == '}') {
            break;
        }
        if (c != '\'' && c != '"') {
            i++;
            continue;
        }
        NSRange keyRange = [obj rangeOfString:[NSString stringWithCharacters:&c length:1] options:0 range:NSMakeRange(i + 1, len - i - 1)];
        if (keyRange.location == NSNotFound) {
            break;
        }
        NSString *key = [obj substringWithRange:NSMakeRange(i + 1, keyRange.location - i - 1)];
        i = keyRange.location + 1;
        while (i < len && ([obj characterAtIndex:i] == ' ' || [obj characterAtIndex:i] == ':')) {
            i++;
        }
        if (i >= len) {
            break;
        }
        unichar vc = [obj characterAtIndex:i];
        if (vc == '\'') {
            NSUInteger j = i + 1;
            NSMutableString *val = [NSMutableString string];
            while (j < len) {
                unichar ch = [obj characterAtIndex:j];
                if (ch == '\\' && j + 1 < len) {
                    [val appendFormat:@"%C%C", ch, [obj characterAtIndex:j + 1]];
                    j += 2;
                    continue;
                }
                if (ch == '\'') {
                    break;
                }
                [val appendFormat:@"%C", ch];
                j++;
            }
            dict[key] = kuwoDecodeValue(val);
            i = (j < len) ? j + 1 : len;
        } else if (vc == '{' || vc == '[') {
            unichar open = vc;
            unichar close = (vc == '{') ? '}' : ']';
            NSInteger depth = 0;
            NSUInteger j = i;
            while (j < len) {
                unichar ch = [obj characterAtIndex:j];
                if (ch == '\'' || ch == '"') {
                    unichar quote = ch;
                    j++;
                    while (j < len && [obj characterAtIndex:j] != quote) {
                        if ([obj characterAtIndex:j] == '\\') {
                            j++;
                        }
                        j++;
                    }
                    j++;
                    continue;
                }
                if (ch == open) {
                    depth++;
                } else if (ch == close) {
                    depth--;
                    if (depth == 0) {
                        j++;
                        break;
                    }
                }
                j++;
            }
            i = j;
        } else {
            NSUInteger j = i;
            while (j < len) {
                unichar ch = [obj characterAtIndex:j];
                if (ch == ',' || ch == '}') {
                    break;
                }
                j++;
            }
            NSString *val = [[obj substringWithRange:NSMakeRange(i, j - i)] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([val isEqualToString:@"false"] || [val isEqualToString:@"null"]) {
                val = @"";
            } else if ([val isEqualToString:@"true"]) {
                val = @"1";
            }
            dict[key] = val;
            i = j;
        }
    }
    return dict;
}

/// 从响应文本中提取 abslist 数组内的所有对象
static NSArray<NSDictionary *> *kuwoParseItems(NSString *body) {
    NSMutableArray *items = [NSMutableArray array];
    NSRange absRange = [body rangeOfString:@"abslist"];
    if (absRange.location == NSNotFound) {
        return items;
    }
    NSUInteger len = body.length;
    NSUInteger i = absRange.location + absRange.length;
    while (i < len && [body characterAtIndex:i] != '[') {
        i++;
    }
    if (i >= len) {
        return items;
    }
    i++; // 跳过 '['
    while (i < len) {
        unichar c = [body characterAtIndex:i];
        if (c == ' ' || c == ',' || c == '\n' || c == '\r' || c == '\t') {
            i++;
            continue;
        }
        if (c == ']') {
            break;
        }
        if (c == '{') {
            NSInteger depth = 0;
            NSUInteger start = i;
            NSUInteger j = i;
            BOOL found = NO;
            while (j < len) {
                unichar ch = [body characterAtIndex:j];
                if (ch == '\'') {
                    j++;
                    while (j < len && [body characterAtIndex:j] != '\'') {
                        if ([body characterAtIndex:j] == '\\') {
                            j++;
                        }
                        j++;
                    }
                    j++;
                    continue;
                }
                if (ch == '{') {
                    depth++;
                } else if (ch == '}') {
                    depth--;
                    if (depth == 0) {
                        j++;
                        found = YES;
                        break;
                    }
                }
                j++;
            }
            if (!found) {
                break;
            }
            NSString *objText = [body substringWithRange:NSMakeRange(start, j - start)];
            [items addObject:kuwoParseObject(objText)];
            i = j;
        } else {
            i++;
        }
    }
    return items;
}

#pragma mark - Adapter

@interface KuwoAdapter : NSObject <OnlineSourceAdapter>
@end

@implementation KuwoAdapter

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
            completion(nil, OnlineMakeError(@"酷我搜索地址无效，请检查 API 源设置"));
        });
        return nil;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12];
    [request setValue:kKuwoUserAgent forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"https://www.kuwo.cn/" forHTTPHeaderField:@"Referer"];

    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, OnlineMakeError([NSString stringWithFormat:@"酷我搜索失败：%@", error.localizedDescription]));
            });
            return;
        }
        NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSString *body = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        if (status != 200 || body.length == 0) {
            // 尝试 GB18030 解码
            if (!body && data) {
                NSStringEncoding gbk = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
                body = [[NSString alloc] initWithData:data encoding:gbk];
            }
        }
        if (body.length == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil, OnlineMakeError(@"酷我返回数据为空"));
            });
            return;
        }
        NSArray<NSDictionary *> *items = kuwoParseItems(body);
        NSMutableArray<OnlineSong *> *songs = [NSMutableArray array];
        for (NSDictionary *item in items) {
            @autoreleasepool {
                NSString *title = item[@"SONGNAME"];
                if (title.length == 0) title = item[@"NAME"];
                NSString *rid = item[@"MUSICRID"];
                if ([rid hasPrefix:@"MUSIC_"]) {
                    rid = [rid substringFromIndex:6];
                }
                if (rid.length == 0) rid = item[@"DC_TARGETID"];
                if (title.length == 0 || rid.length == 0 || [rid isEqualToString:@"0"]) {
                    continue;
                }
                OnlineSong *song = [[OnlineSong alloc] init];
                song.remoteId = rid;
                song.title = title;
                song.artist = item[@"ARTIST"] ?: @"";
                song.album = item[@"ALBUM"] ?: @"";
                song.duration = [item[@"DURATION"] doubleValue];
                song.sourceId = source.sourceId;
                song.sourceName = source.name;
                song.sourceType = source.type;
                song.isVideo = NO;
                if (source.lyricURL.length > 0) {
                    song.lyricURL = [APISource expandTemplate:source.lyricURL placeholders:@{@"id": rid, @"rid": rid}];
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
    NSDictionary *values = @{
                             @"id": song.remoteId ?: @"",
                             @"rid": song.remoteId ?: @"",
                             @"hash": song.extraHash ?: @"",
                             @"keyword": [NetworkUtils urlEncode:song.title ?: @""],
                             };
    NSString *urlString = [APISource expandTemplate:source.downloadURL placeholders:values];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil, nil, OnlineMakeError(@"酷我下载地址无效，请检查 API 源设置"));
        });
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:12];
    [request setValue:kKuwoUserAgent forHTTPHeaderField:@"User-Agent"];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSString *mediaURLString = nil;
        NSString *failure = nil;
        if (error) {
            failure = [NSString stringWithFormat:@"酷我地址解析失败：%@", error.localizedDescription];
        } else {
            NSString *body = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
            NSString *trimmed = [body stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
            if ([trimmed hasPrefix:@"http://"] || [trimmed hasPrefix:@"https://"]) {
                // anti.s convert_url 直接返回纯文本地址
                mediaURLString = trimmed;
            } else if (trimmed.length > 0) {
                NSData *jsonData = [trimmed dataUsingEncoding:NSUTF8StringEncoding];
                id object = [NSJSONSerialization JSONObjectWithData:jsonData options:0 error:nil];
                if ([object isKindOfClass:[NSDictionary class]]) {
                    NSString *u = [object[@"url"] description] ?: @"";
                    if ([u hasPrefix:@"http://"] || [u hasPrefix:@"https://"]) {
                        mediaURLString = u;
                    } else {
                        failure = [object[@"msg"] description] ?: @"该歌曲需要付费或暂无版权";
                    }
                }
            }
            if (mediaURLString.length == 0 && failure.length == 0) {
                failure = @"该歌曲需要付费或暂无版权";
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (mediaURLString.length > 0) {
                NSURL *mediaURL = [NSURL URLWithString:mediaURLString];
                NSString *ext = [[mediaURL pathExtension] lowercaseString];
                if (![ext isEqualToString:@"mp3"] && ![ext isEqualToString:@"m4a"] && ![ext isEqualToString:@"flac"] && ![ext isEqualToString:@"aac"] && ![ext isEqualToString:@"wav"]) {
                    ext = @"mp3";
                }
                completion(mediaURL, ext, nil);
            } else {
                completion(nil, nil, OnlineMakeError(failure ?: @"酷我地址解析失败"));
            }
        });
    }];
    [task resume];
}

- (void)fetchLyricsForSong:(OnlineSong *)song source:(APISource *)source completion:(OnlineLyricCallback)completion {
    if (source.lyricURL.length == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil, nil);
        });
        return;
    }
    NSString *urlString = [APISource expandTemplate:source.lyricURL placeholders:@{@"id": song.remoteId ?: @"", @"rid": song.remoteId ?: @""}];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil, nil);
        });
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:10];
    [request setValue:kKuwoUserAgent forHTTPHeaderField:@"User-Agent"];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSString *lrcText = nil;
        if (!error && data.length > 0) {
            id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([object isKindOfClass:[NSDictionary class]]) {
                NSArray *list = object[@"data"][@"lrclist"];
                if ([list isKindOfClass:[NSArray class]] && list.count > 0) {
                    NSMutableArray *lines = [NSMutableArray array];
                    for (NSDictionary *entry in list) {
                        if (![entry isKindOfClass:[NSDictionary class]]) {
                            continue;
                        }
                        NSString *text = [entry[@"lineLyric"] description] ?: @"";
                        text = [SongNameUtil decodeHTMLEntities:text];
                        text = [text stringByReplacingOccurrencesOfString:@"\r" withString:@""];
                        text = [text stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
                        double time = [entry[@"time"] doubleValue];
                        if (time < 0) time = 0;
                        long minutes = (long)(time / 60.0);
                        double seconds = time - minutes * 60.0;
                        [lines addObject:[NSString stringWithFormat:@"[%02ld:%05.2f]%@", minutes, seconds, text]];
                    }
                    if (lines.count > 0) {
                        lrcText = [lines componentsJoinedByString:@"\n"];
                    }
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

id<OnlineSourceAdapter> KCKuwoAdapterCreate(void) {
    return [[KuwoAdapter alloc] init];
}
