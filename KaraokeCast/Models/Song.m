//
//  Song.m
//  KaraokeCast
//

#import "Song.h"
#import "AppPaths.h"

NSString * const SongSourceLocal = @"local";
NSString * const SongSourceOnline = @"online";

@implementation Song

- (BOOL)hasVocal {
    return self.vocalPath.length > 0;
}

- (BOOL)hasInst {
    return self.instPath.length > 0;
}

- (BOOL)hasLyrics {
    return self.lrcPath.length > 0;
}

- (BOOL)hasCover {
    return self.coverPath.length > 0;
}

- (NSString *)displayTitle {
    return self.title.length > 0 ? self.title : @"未知歌曲";
}

- (NSString *)displayArtist {
    return self.artist.length > 0 ? self.artist : @"未知歌手";
}

- (NSString *)absoluteVocalPath {
    return [AppPaths absolutePathForRelative:self.vocalPath];
}

- (NSString *)absoluteInstPath {
    return [AppPaths absolutePathForRelative:self.instPath];
}

- (NSString *)absoluteLrcPath {
    return [AppPaths absolutePathForRelative:self.lrcPath];
}

- (NSString *)absoluteCoverPath {
    return [AppPaths absolutePathForRelative:self.coverPath];
}

- (NSString *)relativePathForKind:(SongFileKind)kind {
    return kind == SongFileKindInst ? self.instPath : self.vocalPath;
}

- (NSString *)absolutePathForKind:(SongFileKind)kind {
    return [AppPaths absolutePathForRelative:[self relativePathForKind:kind]];
}

- (BOOL)hasFileForKind:(SongFileKind)kind {
    return [self relativePathForKind:kind].length > 0;
}

- (NSString *)primaryRelativePath {
    if (self.vocalPath.length > 0) {
        return self.vocalPath;
    }
    return self.instPath;
}

- (SongFileKind)primaryKind {
    return self.vocalPath.length > 0 ? SongFileKindVocal : SongFileKindInst;
}

- (SongFileKind)defaultKind {
    return self.instPath.length > 0 ? SongFileKindInst : SongFileKindVocal;
}

+ (NSString *)kindFolderName:(SongFileKind)kind {
    return kind == SongFileKindInst ? @"inst" : @"vocal";
}

+ (SongFileKind)kindFromFolderName:(NSString *)name {
    if ([[name lowercaseString] isEqualToString:@"inst"]) {
        return SongFileKindInst;
    }
    return SongFileKindVocal;
}

@end
