//
//  SongNameUtil.m
//  KaraokeCast
//

#import "SongNameUtil.h"

@implementation SongNameUtil

+ (NSString *)decodeHTMLEntities:(NSString *)string {
    if (string.length == 0) {
        return @"";
    }
    NSString *result = string;
    if ([result rangeOfString:@"&"].location == NSNotFound) {
        return result;
    }
    result = [result stringByReplacingOccurrencesOfString:@"&nbsp;" withString:@" "];
    result = [result stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
    result = [result stringByReplacingOccurrencesOfString:@"&quot;" withString:@"\""];
    result = [result stringByReplacingOccurrencesOfString:@"&apos;" withString:@"'"];
    result = [result stringByReplacingOccurrencesOfString:@"&#39;" withString:@"'"];
    result = [result stringByReplacingOccurrencesOfString:@"&lt;" withString:@"<"];
    result = [result stringByReplacingOccurrencesOfString:@"&gt;" withString:@">"];
    // 数字实体 &#NNN;
    if ([result rangeOfString:@"&#"].location != NSNotFound) {
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"&#(\\d{2,6});" options:0 error:nil];
        NSArray *matches = [regex matchesInString:result options:0 range:NSMakeRange(0, result.length)];
        for (NSInteger i = (NSInteger)matches.count - 1; i >= 0; i--) {
            NSTextCheckingResult *m = matches[i];
            NSString *numStr = [result substringWithRange:[m rangeAtIndex:1]];
            int code = [numStr intValue];
            if (code > 0 && code < 0x110000) {
                NSString *ch = [NSString stringWithFormat:@"%C", (unichar)code];
                result = [result stringByReplacingCharactersInRange:m.range withString:ch];
            }
        }
    }
    return result;
}

+ (NSArray<NSString *> *)accompanimentKeywords {
    static NSArray *keywords = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        keywords = @[@"伴奏", @"伴唱", @"消音", @"去人声", @"无人声", @"纯音乐", @"卡拉ok", @"ktv",
                     @"karaoke", @"instrumental", @"演奏版", @"静音版", @"音乐版", @"消原唱"];
    });
    return keywords;
}

+ (BOOL)containsAccompanimentKeyword:(NSString *)text {
    if (text.length == 0) {
        return NO;
    }
    NSString *lower = [text lowercaseString];
    for (NSString *kw in [self accompanimentKeywords]) {
        if ([lower rangeOfString:kw].location != NSNotFound) {
            return YES;
        }
    }
    // "(inst)" / "（inst）" / "[inst]"
    if ([lower rangeOfString:@"(inst)"].location != NSNotFound ||
        [lower rangeOfString:@"（inst）"].location != NSNotFound ||
        [lower rangeOfString:@"[inst]"].location != NSNotFound) {
        return YES;
    }
    return NO;
}

+ (BOOL)isAccompanimentTitle:(NSString *)title {
    if (title.length == 0) {
        return NO;
    }
    return [self containsAccompanimentKeyword:title];
}

+ (NSString *)cleanTitle:(NSString *)title {
    if (title.length == 0) {
        return @"";
    }
    NSString *result = [self decodeHTMLEntities:title];

    // 1. 去掉包含伴奏关键词的括号片段：(...) （...） [...] 【...】
    NSString *openChars = @"([【（";
    NSString *closeChars = @")]】）";
    for (int round = 0; round < 12; round++) {
        BOOL removed = NO;
        NSInteger len = (NSInteger)result.length;
        for (NSInteger i = 0; i < len && !removed; i++) {
            unichar open = [result characterAtIndex:(NSUInteger)i];
            NSRange openRange = [openChars rangeOfString:[NSString stringWithCharacters:&open length:1]];
            if (openRange.location == NSNotFound) {
                continue;
            }
            // 找到对应类型的右括号
            unichar closeChar = [self matchingCloseForOpen:open];
            NSRange searchRange = NSMakeRange((NSUInteger)i + 1, (NSUInteger)len - (NSUInteger)i - 1);
            NSRange closeRange = [result rangeOfString:[NSString stringWithCharacters:&closeChar length:1] options:0 range:searchRange];
            if (closeRange.location == NSNotFound) {
                continue;
            }
            NSRange innerRange = NSMakeRange((NSUInteger)i + 1, closeRange.location - (NSUInteger)i - 1);
            NSString *inner = [result substringWithRange:innerRange];
            if ([self containsAccompanimentKeyword:inner]) {
                NSRange fullRange = NSMakeRange((NSUInteger)i, closeRange.location - (NSUInteger)i + 1);
                result = [result stringByReplacingCharactersInRange:fullRange withString:@""];
                removed = YES;
            }
        }
        if (!removed) {
            break;
        }
    }

    // 2. 去掉 " - 伴奏版" / "- KTV版" 之类的尾段
    NSArray *parts = [result componentsSeparatedByString:@" - "];
    if (parts.count > 1) {
        NSMutableArray *kept = [NSMutableArray array];
        for (NSUInteger i = 0; i < parts.count; i++) {
            NSString *part = parts[i];
            BOOL isTail = (i > 0);
            if (isTail && [self containsAccompanimentKeyword:part]) {
                continue;
            }
            [kept addObject:part];
        }
        result = [kept componentsJoinedByString:@" - "];
    }

    result = [self collapseSpaces:result];
    return result;
}

+ (unichar)matchingCloseForOpen:(unichar)open {
    switch (open) {
        case '(': return ')';
        case '[': return ']';
        case '【': return '】';
        case '（': return '）';
        default: return ')';
    }
}

+ (NSString *)collapseSpaces:(NSString *)string {
    if (string.length == 0) {
        return @"";
    }
    NSString *result = string;
    while ([result rangeOfString:@"  "].location != NSNotFound) {
        result = [result stringByReplacingOccurrencesOfString:@"  " withString:@" "];
    }
    result = [result stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return result;
}

+ (NSString *)sanitizeFileName:(NSString *)name {
    if (name.length == 0) {
        return @"未命名";
    }
    NSMutableString *result = [NSMutableString stringWithCapacity:name.length];
    NSCharacterSet *illegal = [NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|\r\n\t"];
    for (NSUInteger i = 0; i < name.length; i++) {
        unichar ch = [name characterAtIndex:i];
        if (ch < 0x20 || ch == 0x7F || [illegal characterIsMember:ch]) {
            [result appendString:@" "];
        } else {
            [result appendFormat:@"%C", ch];
        }
    }
    NSString *cleaned = [self collapseSpaces:result];
    // 去掉首尾的点与空格（避免生成隐藏文件或 "." ".."）
    cleaned = [cleaned stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ."]];
    if (cleaned.length == 0) {
        return @"未命名";
    }
    if (cleaned.length > 80) {
        NSRange range = [cleaned rangeOfComposedCharacterSequencesForRange:NSMakeRange(0, 80)];
        cleaned = [[cleaned substringWithRange:range] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    }
    return cleaned.length > 0 ? cleaned : @"未命名";
}

+ (NSString *)baseNameForTitle:(NSString *)title artist:(NSString *)artist {
    NSString *clean = [self cleanTitle:title];
    if (clean.length == 0) {
        clean = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    NSString *cleanArtist = [self collapseSpaces:[self decodeHTMLEntities:artist ?: @""]];
    NSString *combined = cleanArtist.length > 0
        ? [NSString stringWithFormat:@"%@ - %@", cleanArtist, clean]
        : clean;
    return [self sanitizeFileName:combined];
}

+ (NSString *)titleFromBaseName:(NSString *)baseName {
    if (baseName.length == 0) {
        return @"";
    }
    NSRange sep = [baseName rangeOfString:@" - "];
    if (sep.location != NSNotFound) {
        return [[baseName substringFromIndex:sep.location + sep.length] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    }
    return baseName;
}

+ (NSString *)artistFromBaseName:(NSString *)baseName {
    if (baseName.length == 0) {
        return @"";
    }
    NSRange sep = [baseName rangeOfString:@" - "];
    if (sep.location != NSNotFound) {
        return [[baseName substringToIndex:sep.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    }
    return @"";
}

+ (NSString *)baseNameFromFileName:(NSString *)fileName {
    if (fileName.length == 0) {
        return @"";
    }
    NSString *base = [fileName stringByDeletingPathExtension];
    NSString *lower = [base lowercaseString];
    NSArray *suffixes = @[@"_vocal", @"_inst", @"-vocal", @"-inst", @"_原唱", @"_伴奏"];
    for (NSString *suffix in suffixes) {
        if ([lower hasSuffix:suffix] && base.length > suffix.length) {
            base = [[base substringToIndex:base.length - suffix.length] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            break;
        }
    }
    return [self collapseSpaces:base];
}

@end
