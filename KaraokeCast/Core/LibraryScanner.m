//
//  LibraryScanner.m
//  KaraokeCast
//

#import "LibraryScanner.h"
#import "AppPaths.h"
#import "CacheManager.h"
#import "DatabaseManager.h"
#import "MD5Util.h"
#import "PinyinHelper.h"
#import "SongNameUtil.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#include <math.h>

@implementation LibraryScanner

+ (instancetype)sharedScanner {
    static LibraryScanner *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[LibraryScanner alloc] init];
    });
    return instance;
}

- (void)scanAsyncWithCompletion:(void (^)(NSInteger, NSInteger))completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSDictionary *stats = [self scanSync];
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:LibraryDidChangeNotification object:nil];
            if (completion) {
                completion([stats[@"imported"] integerValue], [stats[@"updated"] integerValue]);
            }
        });
    });
}

- (BOOL)deleteSong:(Song *)song {
    if (!song || song.songId <= 0) {
        return NO;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *files = @[song.absoluteVocalPath ?: @"", song.absoluteInstPath ?: @"",
                       song.absoluteLrcPath ?: @"", song.absoluteCoverPath ?: @""];
    for (NSString *path in files) {
        if (path.length > 0 && [AppPaths relativePathForAbsolute:path] != nil) {
            [fm removeItemAtPath:path error:nil];
        }
    }
    [[CacheManager sharedManager] clearCorruptedFlag:song.songId];
    BOOL ok = [[DatabaseManager sharedManager] deleteSongById:song.songId];
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:LibraryDidChangeNotification object:nil];
    });
    return ok;
}

#pragma mark - Synchronous scan (background thread)

- (NSDictionary *)scanSync {
    DatabaseManager *db = [DatabaseManager sharedManager];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSInteger imported = 0;
    NSInteger updated = 0;

    // ---------- 1. 收集文件并按"清洗后的基础名"分组 ----------
    NSMutableDictionary<NSString *, NSMutableDictionary *> *groups = [NSMutableDictionary dictionary];
    NSArray *kinds = @[@"vocal", @"inst"];
    for (NSString *kind in kinds) {
        NSString *dir = [AppPaths absolutePathForRelative:kind];
        NSArray *names = [fm contentsOfDirectoryAtPath:dir error:nil] ?: @[];
        for (NSString *name in names) {
            if ([name hasPrefix:@"."]) {
                continue;
            }
            NSString *ext = [[name pathExtension] lowercaseString];
            if (![AppPaths isMediaExtension:ext]) {
                continue;
            }
            NSString *rawBase = [SongNameUtil baseNameFromFileName:name];
            if (rawBase.length == 0) {
                continue;
            }
            NSString *cleanedBase = [SongNameUtil cleanTitle:rawBase];
            if (cleanedBase.length == 0) {
                cleanedBase = rawBase;
            }
            NSString *key = [cleanedBase lowercaseString];
            NSMutableDictionary *group = groups[key];
            if (!group) {
                group = [NSMutableDictionary dictionaryWithDictionary:@{@"base": cleanedBase}];
                groups[key] = group;
            }
            // 同一分组同一类型出现多个文件时，优先保留不带 _vocal/_inst 后缀的原始命名文件
            NSDictionary *existing = group[kind];
            BOOL preferNew = NO;
            if (!existing) {
                preferNew = YES;
            } else {
                BOOL existingHasSuffix = [self fileNameHasKindSuffix:existing[@"fileName"]];
                BOOL newHasSuffix = [self fileNameHasKindSuffix:name];
                if (existingHasSuffix && !newHasSuffix) {
                    preferNew = YES;
                }
            }
            if (preferNew) {
                group[kind] = @{@"fileName": name, @"rel": [kind stringByAppendingPathComponent:name]};
            }
        }
    }

    // ---------- 2. 现有数据库快照 ----------
    NSArray<Song *> *snapshot = [db allSongs];
    NSMutableDictionary<NSString *, Song *> *pathToSong = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSNumber *> *md5ToSongId = [NSMutableDictionary dictionary];
    for (Song *s in snapshot) {
        if (s.vocalPath.length > 0) pathToSong[s.vocalPath] = s;
        if (s.instPath.length > 0) pathToSong[s.instPath] = s;
        if (s.fileMd5.length > 0) md5ToSongId[s.fileMd5] = @(s.songId);
    }
    NSMutableDictionary<NSString *, NSString *> *md5Cache = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSTimeInterval> *durationCache = [NSMutableDictionary dictionary];

    // ---------- 3. 入库 / 更新 ----------
    for (NSString *key in groups) {
        @autoreleasepool {
            NSDictionary *group = groups[key];
            NSString *base = group[@"base"];
            NSString *vocalRel = [group[@"vocal"] isKindOfClass:[NSDictionary class]] ? group[@"vocal"][@"rel"] : nil;
            NSString *instRel = [group[@"inst"] isKindOfClass:[NSDictionary class]] ? group[@"inst"][@"rel"] : nil;

            NSString *title = [SongNameUtil titleFromBaseName:base];
            NSString *artist = [SongNameUtil artistFromBaseName:base];

            // 已有记录：先按路径匹配，再按 歌名+歌手 匹配（与在线下载入库保持一致）
            Song *song = nil;
            if (vocalRel.length > 0) song = pathToSong[vocalRel];
            if (!song && instRel.length > 0) song = pathToSong[instRel];
            if (!song) song = [db songWithTitle:title artist:artist];

            // MD5 去重：与其它歌曲重复的文件跳过
            NSString *vocalMd5 = nil;
            NSString *instMd5 = nil;
            if (vocalRel.length > 0) {
                vocalMd5 = [self md5ForRelative:vocalRel cache:md5Cache];
                NSNumber *owner = vocalMd5 ? md5ToSongId[vocalMd5] : nil;
                if (owner && (!song || owner.integerValue != song.songId)) {
                    NSLog(@"[Scanner] 跳过重复文件(原唱): %@", vocalRel);
                    vocalRel = nil;
                }
            }
            if (instRel.length > 0) {
                instMd5 = [self md5ForRelative:instRel cache:md5Cache];
                NSNumber *owner = instMd5 ? md5ToSongId[instMd5] : nil;
                if (owner && (!song || owner.integerValue != song.songId)) {
                    NSLog(@"[Scanner] 跳过重复文件(伴奏): %@", instRel);
                    instRel = nil;
                }
            }
            if (vocalRel.length == 0 && instRel.length == 0) {
                continue;
            }

            if (song) {
                BOOL changed = NO;
                if (![self sameString:song.vocalPath other:vocalRel]) {
                    song.vocalPath = vocalRel;
                    changed = YES;
                }
                if (![self sameString:song.instPath other:instRel]) {
                    song.instPath = instRel;
                    changed = YES;
                }
                if (song.title.length == 0) {
                    song.title = title;
                    changed = YES;
                }
                if (song.artist.length == 0 && artist.length > 0) {
                    song.artist = artist;
                    changed = YES;
                }
                if (song.pinyinAbbr.length == 0) {
                    song.pinyinAbbr = [PinyinHelper pinyinAbbreviationForString:[NSString stringWithFormat:@"%@ %@", song.title ?: @"", song.artist ?: @""]];
                    changed = YES;
                }
                // 歌词 / 封面
                NSString *lrcRel = [self existingRelative:[NSString stringWithFormat:@"lrc/%@.lrc", base]];
                if (![self sameString:song.lrcPath other:lrcRel]) {
                    song.lrcPath = lrcRel;
                    changed = YES;
                }
                NSString *coverRel = [self coverRelativeForBase:base];
                if (coverRel.length > 0 && ![self sameString:song.coverPath other:coverRel]) {
                    song.coverPath = coverRel;
                    changed = YES;
                }
                // 主文件 MD5 / 总大小 / 时长
                NSString *primaryRel = song.vocalPath.length > 0 ? song.vocalPath : song.instPath;
                NSString *primaryMd5 = [self md5ForRelative:primaryRel cache:md5Cache];
                long long totalSize = [self sizeForRelative:song.vocalPath] + [self sizeForRelative:song.instPath];
                if (totalSize > 0 && totalSize != song.fileSize) {
                    song.fileSize = totalSize;
                    changed = YES;
                }
                if (primaryMd5.length > 0 && ![self sameString:primaryMd5 other:song.fileMd5]) {
                    song.fileMd5 = primaryMd5;
                    changed = YES;
                }
                if (song.duration <= 0 && primaryRel.length > 0) {
                    NSTimeInterval d = [self durationForRelative:primaryRel cache:durationCache];
                    if (d > 0) {
                        song.duration = d;
                        changed = YES;
                    }
                }
                if (changed) {
                    if ([db updateSong:song]) {
                        updated++;
                    }
                }
                if (vocalMd5.length > 0) md5ToSongId[vocalMd5] = @(song.songId);
                if (instMd5.length > 0) md5ToSongId[instMd5] = @(song.songId);
            } else {
                Song *newSong = [[Song alloc] init];
                newSong.title = title;
                newSong.artist = artist;
                newSong.album = @"";
                newSong.pinyinAbbr = [PinyinHelper pinyinAbbreviationForString:[NSString stringWithFormat:@"%@ %@", title, artist]];
                newSong.vocalPath = vocalRel;
                newSong.instPath = instRel;
                newSong.lrcPath = [self existingRelative:[NSString stringWithFormat:@"lrc/%@.lrc", base]];
                newSong.coverPath = [self coverRelativeForBase:base];
                newSong.source = SongSourceLocal;
                newSong.fileSize = [self sizeForRelative:vocalRel] + [self sizeForRelative:instRel];
                NSString *primaryRel = vocalRel.length > 0 ? vocalRel : instRel;
                newSong.fileMd5 = [self md5ForRelative:primaryRel cache:md5Cache];
                newSong.duration = [self durationForRelative:primaryRel cache:durationCache];
                newSong.createdAt = [NSDate date];
                if ([db insertSong:newSong]) {
                    imported++;
                    if (vocalMd5.length > 0) md5ToSongId[vocalMd5] = @(newSong.songId);
                    if (instMd5.length > 0) md5ToSongId[instMd5] = @(newSong.songId);
                }
            }
        }
    }

    // ---------- 4. 清理已不存在的文件引用 ----------
    for (Song *old in snapshot) {
        @autoreleasepool {
            Song *current = [db songById:old.songId];
            if (!current) {
                continue;
            }
            BOOL changed = NO;
            if (current.vocalPath.length > 0 && ![fm fileExistsAtPath:current.absoluteVocalPath]) {
                current.vocalPath = nil;
                changed = YES;
            }
            if (current.instPath.length > 0 && ![fm fileExistsAtPath:current.absoluteInstPath]) {
                current.instPath = nil;
                changed = YES;
            }
            if (current.lrcPath.length > 0 && ![fm fileExistsAtPath:current.absoluteLrcPath]) {
                current.lrcPath = nil;
                changed = YES;
            }
            if (current.coverPath.length > 0 && ![fm fileExistsAtPath:current.absoluteCoverPath]) {
                current.coverPath = nil;
                changed = YES;
            }
            if (!changed) {
                continue;
            }
            if (current.vocalPath.length == 0 && current.instPath.length == 0) {
                [db deleteSongById:current.songId];
                [[CacheManager sharedManager] clearCorruptedFlag:current.songId];
            } else {
                NSString *primaryRel = current.vocalPath.length > 0 ? current.vocalPath : current.instPath;
                current.fileMd5 = [self md5ForRelative:primaryRel cache:md5Cache];
                current.fileSize = [self sizeForRelative:current.vocalPath] + [self sizeForRelative:current.instPath];
                if ([db updateSong:current]) {
                    updated++;
                }
            }
        }
    }

    return @{@"imported": @(imported), @"updated": @(updated)};
}

#pragma mark - Helpers

- (BOOL)sameString:(NSString *)a other:(NSString *)b {
    NSString *x = a ?: @"";
    NSString *y = b ?: @"";
    return [x isEqualToString:y];
}

- (BOOL)fileNameHasKindSuffix:(NSString *)fileName {
    NSString *base = [[fileName stringByDeletingPathExtension] lowercaseString];
    NSArray *suffixes = @[@"_vocal", @"_inst", @"-vocal", @"-inst", @"_原唱", @"_伴奏"];
    for (NSString *suffix in suffixes) {
        if ([base hasSuffix:suffix]) {
            return YES;
        }
    }
    return NO;
}

- (NSString *)existingRelative:(NSString *)rel {
    NSString *abs = [AppPaths absolutePathForRelative:rel];
    if (abs.length > 0 && [[NSFileManager defaultManager] fileExistsAtPath:abs]) {
        return rel;
    }
    return nil;
}

- (NSString *)coverRelativeForBase:(NSString *)base {
    NSArray *exts = @[@"jpg", @"jpeg", @"png"];
    for (NSString *ext in exts) {
        NSString *rel = [NSString stringWithFormat:@"covers/%@.%@", base, ext];
        if ([self existingRelative:rel]) {
            return rel;
        }
    }
    return nil;
}

- (long long)sizeForRelative:(NSString *)rel {
    if (rel.length == 0) {
        return 0;
    }
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:[AppPaths absolutePathForRelative:rel] error:nil];
    if (!attrs) {
        return 0;
    }
    return [attrs[NSFileSize] longLongValue];
}

- (NSString *)md5ForRelative:(NSString *)rel cache:(NSMutableDictionary<NSString *, NSString *> *)cache {
    if (rel.length == 0) {
        return nil;
    }
    NSString *cached = cache[rel];
    if (cached) {
        return cached;
    }
    NSString *md5 = [MD5Util md5OfFileAtPath:[AppPaths absolutePathForRelative:rel]];
    if (md5.length > 0) {
        cache[rel] = md5;
    }
    return md5;
}

- (NSTimeInterval)durationForRelative:(NSString *)rel cache:(NSMutableDictionary<NSString *, NSNumber *> *)cache {
    if (rel.length == 0) {
        return 0;
    }
    NSNumber *cached = cache[rel];
    if (cached) {
        return [cached doubleValue];
    }
    NSTimeInterval duration = [self durationForAbsolutePath:[AppPaths absolutePathForRelative:rel]];
    cache[rel] = @(duration);
    return duration;
}

- (NSTimeInterval)durationForAbsolutePath:(NSString *)absPath {
    if (absPath.length == 0) {
        return 0;
    }
    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:[NSURL fileURLWithPath:absPath]
                                            options:@{AVURLAssetPreferPreciseDurationAndTimingKey: @NO}];
    CMTime duration = asset.duration;
    if (!CMTIME_IS_VALID(duration)) {
        return 0;
    }
    double seconds = CMTimeGetSeconds(duration);
    if (isnan(seconds) || isinf(seconds) || seconds <= 0 || seconds > 24 * 3600) {
        return 0;
    }
    return seconds;
}

@end
