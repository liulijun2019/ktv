//
//  PinyinHelper.m
//  KaraokeCast
//

#import "PinyinHelper.h"
#include <string.h>
#include <stdlib.h>

enum {
    kCJKFirst = 0x4E00,
    kCJKLast = 0x9FFF,
    kCJKCount = kCJKLast - kCJKFirst + 1,
};

static char sInitialMap[kCJKCount];
static char sLingInitial = 0; // "〇" 等表外字符
static BOOL sLoaded = NO;
static dispatch_once_t sLoadOnce;

@implementation PinyinHelper

+ (void)loadMap {
    dispatch_once(&sLoadOnce, ^{
        memset(sInitialMap, 0, sizeof(sInitialMap));
        NSString *path = [[NSBundle mainBundle] pathForResource:@"pinyin_initials" ofType:@"txt"];
        if (path.length == 0) {
            sLoaded = YES;
            return;
        }
        NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
        NSString *content = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
        if (content.length == 0) {
            sLoaded = YES;
            return;
        }
        [content enumerateLinesUsingBlock:^(NSString *line, BOOL *stop) {
            if (line.length < 3) {
                return;
            }
            unichar ch = [line characterAtIndex:0];
            unichar letter = 0;
            for (NSUInteger i = 1; i < line.length; i++) {
                unichar c = [line characterAtIndex:i];
                if (c >= 'a' && c <= 'z') {
                    letter = c;
                    break;
                }
                if (c >= 'A' && c <= 'Z') {
                    letter = (unichar)(c - 'A' + 'a');
                    break;
                }
            }
            if (letter == 0) {
                return;
            }
            if (ch >= kCJKFirst && ch <= kCJKLast) {
                sInitialMap[ch - kCJKFirst] = (char)letter;
            } else if (ch == 0x3007) { // 〇
                sLingInitial = (char)letter;
            }
        }];
        sLoaded = YES;
    });
}

+ (char)initialForCharacter:(unichar)ch {
    [self loadMap];
    if (ch >= kCJKFirst && ch <= kCJKLast) {
        return sInitialMap[ch - kCJKFirst];
    }
    if (ch == 0x3007) {
        return sLingInitial;
    }
    return 0;
}

+ (NSString *)pinyinAbbreviationForString:(NSString *)string {
    if (string.length == 0) {
        return @"";
    }
    [self loadMap];
    NSMutableString *result = [NSMutableString stringWithCapacity:string.length];
    NSUInteger len = string.length;
    unichar *buffer = (unichar *)malloc(sizeof(unichar) * len);
    if (!buffer) {
        return @"";
    }
    [string getCharacters:buffer range:NSMakeRange(0, len)];
    for (NSUInteger i = 0; i < len; i++) {
        unichar ch = buffer[i];
        if (ch >= kCJKFirst && ch <= kCJKLast) {
            char initial = sInitialMap[ch - kCJKFirst];
            if (initial != 0) {
                [result appendFormat:@"%c", initial];
            }
        } else if (ch == 0x3007) {
            if (sLingInitial != 0) {
                [result appendFormat:@"%c", sLingInitial];
            }
        } else if (ch >= 'A' && ch <= 'Z') {
            [result appendFormat:@"%c", (char)(ch - 'A' + 'a')];
        } else if (ch >= 'a' && ch <= 'z') {
            [result appendFormat:@"%c", (char)ch];
        } else if (ch >= '0' && ch <= '9') {
            [result appendFormat:@"%c", (char)ch];
        }
    }
    free(buffer);
    return result;
}

+ (void)resetCache {
    // dispatch_once 无法重置；此方法仅用于保持接口完整性
}

@end
