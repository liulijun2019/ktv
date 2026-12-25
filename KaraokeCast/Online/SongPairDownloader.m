//
//  SongPairDownloader.m
//  KaraokeCast
//

#import "SongPairDownloader.h"
#import "APISource.h"
#import "APISourceManager.h"
#import "DatabaseManager.h"
#import "DownloadManager.h"
#import "OnlineAdapters.h"
#import "OnlineSearchService.h"
#import "SongNameUtil.h"
#include <math.h>

@interface SongPairDownloader ()
@property (nonatomic, strong) NSMutableSet<NSString *> *inflightKeys;
@end

@implementation SongPairDownloader

+ (instancetype)sharedDownloader {
    static SongPairDownloader *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[SongPairDownloader alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _inflightKeys = [NSMutableSet set];
    }
    return self;
}

#pragma mark - Public API

- (void)downloadMissingPartsForSong:(Song *)song completion:(SongPairDownloadCompletion)completion {
    if (!song) {
        if (completion) {
            completion(0, @"歌曲不存在");
        }
        return;
    }
    SongPairPart parts = 0;
    if (!song.hasVocal) {
        parts |= SongPairPartVocal;
    }
    if (!song.hasInst) {
        parts |= SongPairPartInst;
    }
    if (parts == 0) {
        if (completion) {
            completion(0, @"这首歌的原唱和伴唱都已经在曲库里了");
        }
        return;
    }
    [self downloadTitle:song.title artist:song.artist parts:parts completion:completion];
}

- (void)downloadTitle:(NSString *)rawTitle
               artist:(NSString *)rawArtist
                 parts:(SongPairPart)parts
            completion:(SongPairDownloadCompletion)completion {
    // 统一在主线程执行（适配器回调也在主线程）
    if (![NSThread isMainThread]) {
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf downloadTitle:rawTitle artist:rawArtist parts:parts completion:completion];
        });
        return;
    }

    NSString *trimmedRaw = [[SongNameUtil decodeHTMLEntities:rawTitle ?: @""]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *title = [[SongNameUtil cleanTitle:trimmedRaw]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (title.length == 0) {
        title = trimmedRaw;
    }
    NSString *artist = [[SongNameUtil decodeHTMLEntities:rawArtist ?: @""]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (title.length == 0) {
        if (completion) {
            completion(0, @"请先输入歌名");
        }
        return;
    }
    if (parts == 0) {
        parts = SongPairPartAll;
    }

    APISource *source = [self kugouSource];
    if (!source) {
        if (completion) {
            completion(0, @"没有已启用的视频源（酷狗MV），请到「设置 → API 源管理」中启用后再试");
        }
        return;
    }
    id<OnlineSourceAdapter> adapter = [OnlineSearchService adapterForType:APISourceTypeKugouMV];
    if (!adapter) {
        if (completion) {
            completion(0, @"酷狗MV 解析器不可用");
        }
        return;
    }

    DatabaseManager *db = [DatabaseManager sharedManager];
    Song *local = [db songWithTitle:title artist:artist];
    BOOL needVocal = ((parts & SongPairPartVocal) != 0) && !local.hasVocal;
    BOOL needInst = ((parts & SongPairPartInst) != 0) && !local.hasInst;
    if (!needVocal && !needInst) {
        if (completion) {
            completion(0, @"曲库里已经有这首歌的原唱和伴唱了");
        }
        return;
    }

    NSString *flightKey = [NSString stringWithFormat:@"%@|%@|%lu", title, artist, (unsigned long)parts];
    if ([self.inflightKeys containsObject:flightKey]) {
        if (completion) {
            completion(0, @"正在搜索这首歌的视频，请稍候…");
        }
        return;
    }
    [self.inflightKeys addObject:flightKey];

    __weak typeof(self) weakSelf = self;
    SongPairDownloadCompletion finish = ^(NSUInteger queued, NSString *message) {
        typeof(self) strongSelf = weakSelf;
        if (strongSelf) {
            [strongSelf.inflightKeys removeObject:flightKey];
        }
        if (completion) {
            completion(queued, message);
        }
    };

    __block OnlineSong *vocalPick = nil;
    __block OnlineSong *instPick = nil;
    NSTimeInterval knownDuration = local ? local.duration : 0;

    // ---------- 第一步：找原唱视频 ----------
    void (^startInstSearch)(void) = ^{
        NSTimeInterval duration = vocalPick.duration > 0 ? vocalPick.duration : knownDuration;
        NSString *expectedArtist = artist.length > 0 ? artist : (vocalPick.artist ?: @"");
        if (!needInst) {
            [weakSelf finishPairTitle:title
                               artist:expectedArtist
                                parts:parts
                             needVocal:needVocal
                              needInst:needInst
                            vocalPick:vocalPick
                             instPick:nil
                               source:source
                               finish:finish];
            return;
        }
        NSString *base = expectedArtist.length > 0
            ? [NSString stringWithFormat:@"%@ %@", title, expectedArtist]
            : title;
        NSArray<NSString *> *queries = @[
            [base stringByAppendingString:@" 伴奏"],
            [base stringByAppendingString:@" 伴唱"],
            [base stringByAppendingString:@" KTV"],
        ];
        [weakSelf searchAccompanimentWithAdapter:adapter
                                         queries:queries
                                           index:0
                                          source:source
                                   expectedTitle:title
                                  expectedArtist:expectedArtist
                                        duration:duration
                                      completion:^(OnlineSong *pick) {
            instPick = pick;
            [weakSelf finishPairTitle:title
                               artist:expectedArtist
                                parts:parts
                             needVocal:needVocal
                              needInst:needInst
                            vocalPick:vocalPick
                             instPick:instPick
                               source:source
                               finish:finish];
        }];
    };

    if (needVocal) {
        NSString *vocalKeyword = artist.length > 0 ? [NSString stringWithFormat:@"%@ %@", title, artist] : title;
        [adapter searchKeyword:vocalKeyword page:1 count:20 source:source completion:^(NSArray<OnlineSong *> *songs, NSError *error) {
            if (!error && songs.count > 0) {
                vocalPick = [weakSelf bestCandidateIn:songs
                                        expectedTitle:title
                                       expectedArtist:artist
                                             duration:knownDuration
                                    wantAccompaniment:NO];
            }
            if (!vocalPick && artist.length > 0) {
                // 「歌名 歌手」搜不到时退回只用歌名再试一次
                [adapter searchKeyword:title page:1 count:20 source:source completion:^(NSArray<OnlineSong *> *songs2, NSError *error2) {
                    if (!error2 && songs2.count > 0) {
                        vocalPick = [weakSelf bestCandidateIn:songs2
                                                expectedTitle:title
                                               expectedArtist:artist
                                                     duration:knownDuration
                                            wantAccompaniment:NO];
                    }
                    startInstSearch();
                }];
            } else {
                startInstSearch();
            }
        }];
    } else {
        startInstSearch();
    }
}

#pragma mark - Result assembly

- (void)finishPairTitle:(NSString *)title
                 artist:(NSString *)artist
                  parts:(SongPairPart)parts
              needVocal:(BOOL)needVocal
               needInst:(BOOL)needInst
              vocalPick:(OnlineSong *)vocalPick
               instPick:(OnlineSong *)instPick
                 source:(APISource *)source
                 finish:(SongPairDownloadCompletion)finish {
    // 用户没给歌手时用候选里的歌手，保证原唱/伴唱两个文件的基础名一致
    NSString *canonicalArtist = artist;
    if (canonicalArtist.length == 0) {
        if (vocalPick.artist.length > 0) {
            canonicalArtist = vocalPick.artist;
        } else if (instPick.artist.length > 0) {
            canonicalArtist = instPick.artist;
        }
    }
    DownloadManager *dm = [DownloadManager sharedManager];
    NSMutableArray<NSString *> *queuedNames = [NSMutableArray array];
    NSMutableArray<NSString *> *skippedNames = [NSMutableArray array];
    NSMutableArray<NSString *> *missingNames = [NSMutableArray array];

    if (parts & SongPairPartVocal) {
        if (!needVocal) {
            [skippedNames addObject:@"原唱"];
        } else if (vocalPick) {
            OnlineSong *copy = [OnlineSong songWithDictionary:[vocalPick dictionaryRepresentation]];
            copy.title = title;               // 统一为干净歌名 → 与伴唱落同一基础名
            copy.artist = canonicalArtist;
            copy.isVideo = YES;
            if ([dm itemForSong:copy]) {
                [skippedNames addObject:@"原唱"];
            } else {
                DownloadItem *item = [dm enqueueSong:copy source:source];
                if (item) {
                    [queuedNames addObject:@"原唱视频"];
                } else {
                    [missingNames addObject:@"原唱视频"];
                }
            }
        } else {
            [missingNames addObject:@"原唱视频"];
        }
    }

    if (parts & SongPairPartInst) {
        if (!needInst) {
            [skippedNames addObject:@"伴唱"];
        } else if (instPick) {
            OnlineSong *copy = [OnlineSong songWithDictionary:[instPick dictionaryRepresentation]];
            // 带伴奏标记：DownloadItem 落到 inst/；cleanTitle 去掉括号后基础名与原唱一致
            copy.title = [NSString stringWithFormat:@"%@ (KTV伴奏)", title];
            copy.artist = canonicalArtist;
            copy.isVideo = YES;
            if ([dm itemForSong:copy]) {
                [skippedNames addObject:@"伴唱"];
            } else {
                DownloadItem *item = [dm enqueueSong:copy source:source];
                if (item) {
                    [queuedNames addObject:@"伴唱视频"];
                } else {
                    [missingNames addObject:@"伴唱视频"];
                }
            }
        } else {
            [missingNames addObject:@"伴唱视频"];
        }
    }

    NSUInteger queued = queuedNames.count;
    NSMutableArray<NSString *> *lines = [NSMutableArray array];
    if (queued > 0) {
        [lines addObject:[NSString stringWithFormat:@"已加入下载：%@\n到「下载」页可查看进度", [queuedNames componentsJoinedByString:@" + "]]];
    }
    if (skippedNames.count > 0) {
        [lines addObject:[NSString stringWithFormat:@"曲库/队列里已有：%@，已跳过", [skippedNames componentsJoinedByString:@"、"]]];
    }
    if (missingNames.count > 0) {
        [lines addObject:[NSString stringWithFormat:@"没找到：%@", [missingNames componentsJoinedByString:@"、"]]];
        [lines addObject:@"可到「在线」页换个关键词手动搜（如「歌名 伴奏」「歌名 KTV」），或试试带上歌手名"];
    }
    if (lines.count == 0) {
        [lines addObject:@"没有可下载的内容"];
    }
    if (finish) {
        finish(queued, [lines componentsJoinedByString:@"\n"]);
    }
}

#pragma mark - Search helpers

- (APISource *)kugouSource {
    for (APISource *source in [[APISourceManager sharedManager] enabledSourcesForVideo:YES]) {
        if ([source.type isEqualToString:APISourceTypeKugouMV]) {
            return source;
        }
    }
    return nil;
}

- (void)searchAccompanimentWithAdapter:(id<OnlineSourceAdapter>)adapter
                               queries:(NSArray<NSString *> *)queries
                                 index:(NSUInteger)index
                                source:(APISource *)source
                         expectedTitle:(NSString *)title
                        expectedArtist:(NSString *)artist
                              duration:(NSTimeInterval)duration
                            completion:(void (^)(OnlineSong *pick))completion {
    if (index >= queries.count) {
        if (completion) {
            completion(nil);
        }
        return;
    }
    NSString *keyword = queries[index];
    __weak typeof(self) weakSelf = self;
    [adapter searchKeyword:keyword page:1 count:20 source:source completion:^(NSArray<OnlineSong *> *songs, NSError *error) {
        OnlineSong *pick = nil;
        if (!error && songs.count > 0) {
            pick = [weakSelf bestCandidateIn:songs
                               expectedTitle:title
                              expectedArtist:artist
                                    duration:duration
                           wantAccompaniment:YES];
        }
        if (pick) {
            if (completion) {
                completion(pick);
            }
            return;
        }
        [weakSelf searchAccompanimentWithAdapter:adapter
                                         queries:queries
                                           index:index + 1
                                          source:source
                                   expectedTitle:title
                                  expectedArtist:artist
                                        duration:duration
                                      completion:completion];
    }];
}

/// 在候选里挑最合适的一条：歌名必须对得上，再按歌手 / 时长 / 伴奏标注加分
- (OnlineSong *)bestCandidateIn:(NSArray<OnlineSong *> *)songs
                  expectedTitle:(NSString *)title
                 expectedArtist:(NSString *)artist
                       duration:(NSTimeInterval)duration
              wantAccompaniment:(BOOL)wantInst {
    NSString *nt = [self normalizedKey:[SongNameUtil cleanTitle:title ?: @""]];
    NSString *na = [self normalizedKey:artist ?: @""];
    OnlineSong *best = nil;
    NSInteger bestScore = 0;
    for (OnlineSong *song in songs) {
        if (![song isKindOfClass:[OnlineSong class]]) {
            continue;
        }
        if (song.remoteId.length == 0 || song.extraHash.length == 0) {
            continue;
        }
        if (!song.isVideo) {
            continue;
        }
        if ([song isAccompaniment] != wantInst) {
            continue;
        }
        NSString *ct = [self normalizedKey:[song cleanTitle]];
        if (ct.length == 0) {
            continue;
        }
        NSInteger score = 0;
        BOOL titleMatched = NO;
        if (nt.length > 0) {
            if ([ct isEqualToString:nt]) {
                score += 80;
                titleMatched = YES;
            } else if ([ct rangeOfString:nt].location != NSNotFound || [nt rangeOfString:ct].location != NSNotFound) {
                score += 50;
                titleMatched = YES;
            } else {
                double ratio = [self characterOverlapBetween:nt and:ct];
                if (ratio >= 0.75) {
                    score += 40;
                    titleMatched = YES;
                } else if (ratio >= 0.5) {
                    score += 20;
                    titleMatched = YES;
                }
            }
        }
        if (!titleMatched) {
            continue; // 歌名对不上就丢弃，避免配错歌
        }
        NSString *at = [self normalizedKey:song.artist ?: @""];
        if (na.length > 0 && at.length > 0) {
            if ([at rangeOfString:na].location != NSNotFound || [na rangeOfString:at].location != NSNotFound) {
                score += 30;
            }
        }
        if (duration > 0 && song.duration > 0) {
            double diff = fabs(song.duration - duration);
            if (diff <= 8) {
                score += 30;
            } else if (diff <= 25) {
                score += 15;
            } else if (diff > 120) {
                score -= 20;
            }
        }
        // 清晰度优先超高清：MvHashMark 放在 album 位（如 "超高清"/"超清"/"1080P"/"高清"）
        NSString *mark = [song.album uppercaseString] ?: @"";
        if ([mark rangeOfString:@"超高清"].location != NSNotFound || [mark rangeOfString:@"4K"].location != NSNotFound || [mark rangeOfString:@"蓝光"].location != NSNotFound) {
            score += 18;
        } else if ([mark rangeOfString:@"超清"].location != NSNotFound || [mark rangeOfString:@"1080P"].location != NSNotFound) {
            score += 12;
        } else if ([mark rangeOfString:@"高清"].location != NSNotFound || [mark rangeOfString:@"720P"].location != NSNotFound) {
            score += 6;
        } else if ([mark rangeOfString:@"标清"].location != NSNotFound) {
            score -= 4;
        }
        if (wantInst) {
            if ([song.title rangeOfString:@"伴奏"].location != NSNotFound) {
                score += 8;
            } else if ([song.title rangeOfString:@"伴唱"].location != NSNotFound) {
                score += 6;
            }
        } else {
            if ([song.title rangeOfString:@"翻唱"].location != NSNotFound) {
                score -= 20;
            }
        }
        if (score > bestScore) {
            bestScore = score;
            best = song;
        }
    }
    return best;
}

- (NSString *)normalizedKey:(NSString *)string {
    if (string.length == 0) {
        return @"";
    }
    NSString *lower = [string lowercaseString];
    NSCharacterSet *skip = [NSCharacterSet characterSetWithCharactersInString:@" -_()（）[]【】.·&'\"+/|，、~!！?？:：;；"];
    NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    NSMutableString *out = [NSMutableString stringWithCapacity:lower.length];
    for (NSUInteger i = 0; i < lower.length; i++) {
        unichar c = [lower characterAtIndex:i];
        if ([skip characterIsMember:c] || [space characterIsMember:c]) {
            continue;
        }
        [out appendFormat:@"%C", c];
    }
    return out;
}

- (double)characterOverlapBetween:(NSString *)a and:(NSString *)b {
    if (a.length == 0 || b.length == 0) {
        return 0;
    }
    NSMutableSet *set = [NSMutableSet set];
    for (NSUInteger i = 0; i < b.length; i++) {
        [set addObject:@([b characterAtIndex:i])];
    }
    NSUInteger hit = 0;
    for (NSUInteger i = 0; i < a.length; i++) {
        if ([set containsObject:@([a characterAtIndex:i])]) {
            hit++;
        }
    }
    return (double)hit / (double)a.length;
}

@end
