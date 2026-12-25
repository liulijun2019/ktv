//
//  CacheManager.m
//  KaraokeCast
//

#import "CacheManager.h"
#import "AppPaths.h"
#import "DatabaseManager.h"

NSString * const CacheManagerLowSpaceNotification = @"CacheManagerLowSpaceNotification";
NSString * const CacheManagerDidEvictNotification = @"CacheManagerDidEvictNotification";
NSString * const LibraryDidChangeNotification = @"LibraryDidChangeNotification";

static NSString * const kCacheLimitKey = @"ktv.cache.limit.bytes";
static NSString * const kCorruptedKey = @"ktv.corrupted.songIds";
static const long long kDefaultCacheLimit = 2LL * 1024 * 1024 * 1024;
static const long long kLowSpaceThreshold = 500LL * 1024 * 1024;

@implementation CacheManager

+ (instancetype)sharedManager {
    static CacheManager *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[CacheManager alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        [defaults registerDefaults:@{kCacheLimitKey: @(kDefaultCacheLimit)}];
    }
    return self;
}

#pragma mark - Limit setting

+ (NSArray<NSNumber *> *)limitOptions {
    return @[@(512LL * 1024 * 1024), @(1024LL * 1024 * 1024), @(2048LL * 1024 * 1024), @(0)];
}

+ (NSString *)displayNameForLimit:(long long)limitBytes {
    if (limitBytes <= 0) {
        return @"无限制";
    }
    if (limitBytes == 512LL * 1024 * 1024) return @"512 MB";
    if (limitBytes == 1024LL * 1024 * 1024) return @"1 GB";
    if (limitBytes == 2048LL * 1024 * 1024) return @"2 GB";
    return [NSString stringWithFormat:@"%.2f GB", (double)limitBytes / (1024.0 * 1024.0 * 1024.0)];
}

- (long long)cacheLimitBytes {
    id value = [[NSUserDefaults standardUserDefaults] objectForKey:kCacheLimitKey];
    return value ? [value longLongValue] : kDefaultCacheLimit;
}

- (void)setCacheLimitBytes:(long long)cacheLimitBytes {
    if (cacheLimitBytes < 0) {
        cacheLimitBytes = 0;
    }
    [[NSUserDefaults standardUserDefaults] setObject:@(cacheLimitBytes) forKey:kCacheLimitKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

#pragma mark - Disk space

+ (long long)freeSpaceBytes {
    NSError *error = nil;
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfFileSystemForPath:[AppPaths documentsPath] error:&error];
    if (error || !attrs) {
        return -1;
    }
    NSNumber *freeSize = attrs[NSFileSystemFreeSize];
    return freeSize ? [freeSize longLongValue] : -1;
}

+ (BOOL)isLowSpace {
    long long freeBytes = [self freeSpaceBytes];
    return freeBytes >= 0 && freeBytes < kLowSpaceThreshold;
}

#pragma mark - Usage

- (long long)currentCacheUsageBytes {
    NSFileManager *fm = [NSFileManager defaultManager];
    long long total = 0;
    NSArray *dirs = @[[AppPaths vocalDir], [AppPaths instDir], [AppPaths lrcDir], [AppPaths coversDir]];
    for (NSString *dir in dirs) {
        NSArray *names = [fm contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *name in names) {
            if ([name hasPrefix:@"."]) {
                continue;
            }
            NSString *path = [dir stringByAppendingPathComponent:name];
            NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
            if ([[attrs fileType] isEqualToString:NSFileTypeRegular]) {
                total += [attrs[NSFileSize] longLongValue];
            }
        }
    }
    return total;
}

#pragma mark - LRU eviction

- (NSUInteger)enforceLimit {
    long long limit = self.cacheLimitBytes;
    if (limit <= 0) {
        return 0;
    }
    long long usage = [self currentCacheUsageBytes];
    if (usage <= limit) {
        return 0;
    }
    DatabaseManager *db = [DatabaseManager sharedManager];
    NSArray<Song *> *candidates = [db onlineSongsByLeastRecentlyPlayed];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSUInteger evicted = 0;

    for (NSUInteger i = 0; i < candidates.count; i++) {
        // 至少保留"最新入库/最近播放"的最后一首（即刚下载完成的歌曲不会立刻被自己淘汰）
        if (usage <= limit || candidates.count <= 1 || i + 1 >= candidates.count) {
            break;
        }
        Song *song = candidates[i];
        NSArray *files = @[song.absoluteVocalPath ?: @"", song.absoluteInstPath ?: @"",
                           song.absoluteLrcPath ?: @"", song.absoluteCoverPath ?: @""];
        long long freed = 0;
        for (NSString *path in files) {
            if (path.length == 0) {
                continue;
            }
            NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
            if (attrs) {
                freed += [attrs[NSFileSize] longLongValue];
                [fm removeItemAtPath:path error:nil];
            }
        }
        [db deleteSongById:song.songId];
        [self clearCorruptedFlag:song.songId];
        usage -= freed;
        evicted++;
        NSLog(@"[Cache] LRU 淘汰: %@ - %@ (释放 %lld bytes)", song.displayTitle, song.displayArtist, freed);
    }

    if (evicted > 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:CacheManagerDidEvictNotification object:@(evicted)];
            [[NSNotificationCenter defaultCenter] postNotificationName:LibraryDidChangeNotification object:nil];
        });
    }
    return evicted;
}

#pragma mark - Corrupted flags

- (NSMutableSet<NSNumber *> *)corruptedSet {
    static NSMutableSet *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:kCorruptedKey];
        set = [NSMutableSet set];
        for (id item in saved) {
            if ([item isKindOfClass:[NSNumber class]]) {
                [set addObject:item];
            }
        }
    });
    return set;
}

- (void)persistCorruptedSet {
    NSArray *array = [[self corruptedSet] allObjects];
    [[NSUserDefaults standardUserDefaults] setObject:array forKey:kCorruptedKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

- (void)markSongCorrupted:(NSInteger)songId {
    @synchronized (self) {
        [[self corruptedSet] addObject:@(songId)];
        [self persistCorruptedSet];
    }
}

- (void)clearCorruptedFlag:(NSInteger)songId {
    @synchronized (self) {
        if ([[self corruptedSet] containsObject:@(songId)]) {
            [[self corruptedSet] removeObject:@(songId)];
            [self persistCorruptedSet];
        }
    }
}

- (BOOL)isSongCorrupted:(NSInteger)songId {
    @synchronized (self) {
        return [[self corruptedSet] containsObject:@(songId)];
    }
}

@end
