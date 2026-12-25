//
//  AppPaths.m
//  KaraokeCast
//

#import "AppPaths.h"

@implementation AppPaths

+ (NSString *)documentsPath {
    return [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
}

+ (NSString *)vocalDir {
    return [[self documentsPath] stringByAppendingPathComponent:@"vocal"];
}

+ (NSString *)instDir {
    return [[self documentsPath] stringByAppendingPathComponent:@"inst"];
}

+ (NSString *)lrcDir {
    return [[self documentsPath] stringByAppendingPathComponent:@"lrc"];
}

+ (NSString *)coversDir {
    return [[self documentsPath] stringByAppendingPathComponent:@"covers"];
}

+ (NSString *)downloadsDir {
    NSArray *urls = [[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask];
    NSURL *base = urls.firstObject;
    if (!base) {
        base = [NSURL fileURLWithPath:NSTemporaryDirectory()];
    }
    return [[base path] stringByAppendingPathComponent:@"DownloadManager"];
}

+ (void)prepareDirectories {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *dirs = @[[self vocalDir], [self instDir], [self lrcDir], [self coversDir], [self downloadsDir]];
    for (NSString *dir in dirs) {
        if (![fm fileExistsAtPath:dir]) {
            [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
        }
    }
}

+ (NSString *)absolutePathForRelative:(NSString *)relative {
    if (relative.length == 0) {
        return nil;
    }
    return [[self documentsPath] stringByAppendingPathComponent:relative];
}

+ (NSString *)relativePathForAbsolute:(NSString *)absolute {
    if (absolute.length == 0) {
        return nil;
    }
    NSString *docs = [[self documentsPath] stringByStandardizingPath];
    NSString *abs = [absolute stringByStandardizingPath];
    NSString *prefix = [docs stringByAppendingString:@"/"];
    if ([abs hasPrefix:prefix]) {
        return [abs substringFromIndex:prefix.length];
    }
    return nil;
}

+ (NSString *)mimeTypeForPath:(NSString *)path {
    NSString *ext = [[path pathExtension] lowercaseString];
    static NSDictionary *map = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        map = @{
                // 视频
                @"mp4": @"video/mp4",
                @"m4v": @"video/mp4",
                @"mov": @"video/quicktime",
                @"mkv": @"video/x-matroska",
                @"webm": @"video/webm",
                @"ts": @"video/mp2t",
                @"flv": @"video/x-flv",
                @"avi": @"video/x-msvideo",
                @"3gp": @"video/3gpp",
                // 音频
                @"mp3": @"audio/mpeg",
                @"m4a": @"audio/mp4",
                @"aac": @"audio/aac",
                @"flac": @"audio/flac",
                @"wav": @"audio/wav",
                @"ogg": @"audio/ogg",
                @"ape": @"audio/x-ape",
                // 其它
                @"lrc": @"text/plain; charset=utf-8",
                @"txt": @"text/plain; charset=utf-8",
                @"jpg": @"image/jpeg",
                @"jpeg": @"image/jpeg",
                @"png": @"image/png",
                @"gif": @"image/gif",
                };
    });
    NSString *mime = map[ext];
    return mime ?: @"application/octet-stream";
}

+ (BOOL)isVideoExtension:(NSString *)ext {
    static NSSet *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSSet setWithArray:@[@"mp4", @"m4v", @"mov", @"mkv", @"webm", @"ts", @"flv", @"avi", @"3gp"]];
    });
    return [set containsObject:[ext lowercaseString]];
}

+ (BOOL)isAudioExtension:(NSString *)ext {
    static NSSet *set = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        set = [NSSet setWithArray:@[@"mp3", @"m4a", @"aac", @"flac", @"wav", @"ogg", @"ape"]];
    });
    return [set containsObject:[ext lowercaseString]];
}

+ (BOOL)isMediaExtension:(NSString *)ext {
    return [self isVideoExtension:ext] || [self isAudioExtension:ext];
}

@end
