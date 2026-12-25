//
//  LyricsParser.m
//  KaraokeCast
//

#import "LyricsParser.h"
#import "SongNameUtil.h"
#import <CoreFoundation/CoreFoundation.h>

@interface LyricLine ()
@property (nonatomic, assign) NSUInteger order;
@end

@implementation LyricLine

+ (instancetype)lineWithTime:(NSTimeInterval)time text:(NSString *)text {
    LyricLine *line = [[LyricLine alloc] init];
    line.time = time;
    line.text = text ?: @"";
    return line;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<%.2f> %@", self.time, self.text];
}

@end

@implementation LyricsParser

+ (NSTimeInterval)secondsFromTimestampInner:(NSString *)inner {
    if (inner.length == 0) {
        return -1;
    }
    NSRange colon = [inner rangeOfString:@":"];
    if (colon.location == NSNotFound || colon.location == 0 || colon.location + 1 >= inner.length) {
        return -1;
    }
    NSString *minPart = [inner substringToIndex:colon.location];
    NSString *secPart = [inner substringFromIndex:colon.location + 1];
    // 校验字符集：仅允许数字、'.'（秒部分）与 ':'（秒部分最多再有一个冒号，如 00:01:30.00 不常见，忽略）
    NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
    for (NSUInteger i = 0; i < minPart.length; i++) {
        if (![digits characterIsMember:[minPart characterAtIndex:i]]) {
            return -1;
        }
    }
    BOOL dotSeen = NO;
    for (NSUInteger i = 0; i < secPart.length; i++) {
        unichar c = [secPart characterAtIndex:i];
        if (c == '.') {
            if (dotSeen) {
                return -1;
            }
            dotSeen = YES;
        } else if (![digits characterIsMember:c]) {
            return -1;
        }
    }
    if (!dotSeen) {
        // 纯数字秒
    }
    double minutes = [minPart doubleValue];
    double seconds = [secPart doubleValue];
    if (seconds >= 60.0) {
        // 允许（部分歌词写作 [00:75.00]），按实际秒数计算
    }
    return minutes * 60.0 + seconds;
}

+ (NSArray<LyricLine *> *)parseLRC:(NSString *)lrcText {
    if (lrcText.length == 0) {
        return @[];
    }
    NSString *normalized = [lrcText stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
    normalized = [normalized stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    // 去掉 UTF-8 BOM
    if ([normalized hasPrefix:@"\uFEFF"]) {
        normalized = [normalized substringFromIndex:1];
    }
    NSArray<NSString *> *rawLines = [normalized componentsSeparatedByString:@"\n"];

    // 先扫描 [offset:ms]
    double offsetSeconds = 0;
    for (NSString *raw in rawLines) {
        NSString *line = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *lower = [line lowercaseString];
        if ([lower hasPrefix:@"[offset:"]) {
            NSRange end = [line rangeOfString:@"]"];
            if (end.location != NSNotFound && end.location > 8) {
                NSString *value = [line substringWithRange:NSMakeRange(8, end.location - 8)];
                offsetSeconds = [value doubleValue] / 1000.0;
            }
        }
    }

    NSMutableArray<LyricLine *> *result = [NSMutableArray array];
    NSUInteger order = 0;
    for (NSString *raw in rawLines) {
        @autoreleasepool {
            NSString *line = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (line.length < 4 || ![line hasPrefix:@"["]) {
                continue;
            }
            NSMutableArray<NSNumber *> *times = [NSMutableArray array];
            NSUInteger pos = 0;
            NSUInteger len = line.length;
            while (pos < len && [line characterAtIndex:pos] == '[') {
                NSRange close = [line rangeOfString:@"]" options:0 range:NSMakeRange(pos, len - pos)];
                if (close.location == NSNotFound) {
                    break;
                }
                NSString *inner = [line substringWithRange:NSMakeRange(pos + 1, close.location - pos - 1)];
                NSTimeInterval t = [self secondsFromTimestampInner:inner];
                if (t < 0) {
                    break; // 元数据标签如 [ti:] [ar:] 或正文
                }
                [times addObject:@(t)];
                pos = close.location + 1;
            }
            if (times.count == 0) {
                continue;
            }
            NSString *text = [[line substringFromIndex:pos] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            text = [SongNameUtil decodeHTMLEntities:text];
            text = [text stringByReplacingOccurrencesOfString:@"\t" withString:@" "];
            if (text.length == 0) {
                continue; // 间奏空行跳过
            }
            for (NSNumber *tn in times) {
                NSTimeInterval finalTime = [tn doubleValue] - offsetSeconds;
                if (finalTime < 0) {
                    finalTime = 0;
                }
                LyricLine *lyricLine = [LyricLine lineWithTime:finalTime text:text];
                lyricLine.order = order++;
                [result addObject:lyricLine];
            }
        }
    }
    [result sortUsingComparator:^NSComparisonResult(LyricLine *a, LyricLine *b) {
        if (a.time < b.time) return NSOrderedAscending;
        if (a.time > b.time) return NSOrderedDescending;
        if (a.order < b.order) return NSOrderedAscending;
        if (a.order > b.order) return NSOrderedDescending;
        return NSOrderedSame;
    }];
    return [result copy];
}

+ (NSArray<LyricLine *> *)parseLRCFileAtPath:(NSString *)path {
    if (path.length == 0) {
        return @[];
    }
    NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
    if (data.length == 0) {
        return @[];
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) {
        // 老歌词文件常见 GBK/GB18030 编码
        NSStringEncoding gb18030 = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
        text = [[NSString alloc] initWithData:data encoding:gb18030];
    }
    if (!text) {
        text = [[NSString alloc] initWithData:data encoding:NSUnicodeStringEncoding];
    }
    return [self parseLRC:text ?: @""];
}

@end
