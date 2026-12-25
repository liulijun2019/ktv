//
//  SearchEngine.m
//  KaraokeCast
//

#import "SearchEngine.h"
#import "DatabaseManager.h"

@implementation SearchEngine

+ (instancetype)sharedEngine {
    static SearchEngine *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[SearchEngine alloc] init];
    });
    return instance;
}

- (NSArray<Song *> *)searchKeyword:(NSString *)keyword limit:(NSInteger)limit {
    NSString *trimmed = [keyword stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        return @[];
    }
    NSInteger lim = limit > 0 ? limit : 50;
    DatabaseManager *db = [DatabaseManager sharedManager];

    NSMutableArray<Song *> *merged = [NSMutableArray array];
    NSMutableSet<NSNumber *> *seenIds = [NSMutableSet set];
    NSMutableArray<NSString *> *seenKeys = [NSMutableArray array];

    void (^append)(NSArray<Song *> *) = ^(NSArray<Song *> *songs) {
        for (Song *song in songs) {
            NSNumber *sid = @(song.songId);
            if (song.songId > 0) {
                if ([seenIds containsObject:sid]) {
                    continue;
                }
                [seenIds addObject:sid];
            } else {
                // 缺少 id 的行（理论上不存在）按 title+artist 去重
                NSString *key = [NSString stringWithFormat:@"%@|%@", song.displayTitle, song.displayArtist];
                if ([seenKeys containsObject:key]) {
                    continue;
                }
                [seenKeys addObject:key];
            }
            if ((NSInteger)merged.count >= lim) {
                break;
            }
            [merged addObject:song];
        }
    };

    // 1. 中文/通用关键词 → FTS5（前缀通配）
    append([db searchFTSWithKeyword:trimmed limit:lim]);

    // 2. 拼音首字母前缀匹配（输入 "zl" → 周杰伦）
    NSMutableString *pinyinQuery = [NSMutableString string];
    NSString *lower = [trimmed lowercaseString];
    for (NSUInteger i = 0; i < lower.length; i++) {
        unichar ch = [lower characterAtIndex:i];
        if ((ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')) {
            [pinyinQuery appendFormat:@"%C", ch];
        }
    }
    if (pinyinQuery.length > 0) {
        append([db searchPinyinPrefix:pinyinQuery limit:lim]);
    }

    // 3. 标题/歌手/专辑 LIKE 模糊（数字、字母、歌名片段）
    append([db searchLikeKeyword:trimmed limit:lim]);

    return merged;
}

@end
