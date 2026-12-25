//
//  OnlineSong.m
//  KaraokeCast
//

#import "OnlineSong.h"
#import "SongNameUtil.h"

@implementation OnlineSong

- (NSString *)uniqueKey {
    return [NSString stringWithFormat:@"%@:%@", self.sourceId ?: @"", self.remoteId ?: @""];
}

- (BOOL)isAccompaniment {
    return [SongNameUtil isAccompanimentTitle:self.title];
}

- (NSString *)cleanTitle {
    return [SongNameUtil cleanTitle:self.title];
}

- (NSString *)baseName {
    return [SongNameUtil baseNameForTitle:self.title artist:self.artist];
}

- (NSDictionary *)dictionaryRepresentation {
    return @{
             @"remoteId": self.remoteId ?: @"",
             @"title": self.title ?: @"",
             @"artist": self.artist ?: @"",
             @"album": self.album ?: @"",
             @"duration": @(self.duration),
             @"coverURL": self.coverURL ?: @"",
             @"audioURL": self.audioURL ?: @"",
             @"videoURL": self.videoURL ?: @"",
             @"lyricURL": self.lyricURL ?: @"",
             @"sourceId": self.sourceId ?: @"",
             @"sourceName": self.sourceName ?: @"",
             @"sourceType": self.sourceType ?: @"",
             @"isVideo": @(self.isVideo),
             @"extraHash": self.extraHash ?: @"",
             };
}

+ (instancetype)songWithDictionary:(NSDictionary *)dict {
    OnlineSong *song = [[OnlineSong alloc] init];
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return song;
    }
    song.remoteId = [dict[@"remoteId"] description] ?: @"";
    song.title = [dict[@"title"] description] ?: @"";
    song.artist = [dict[@"artist"] description] ?: @"";
    song.album = [dict[@"album"] description] ?: @"";
    song.duration = [dict[@"duration"] doubleValue];
    song.coverURL = [dict[@"coverURL"] description] ?: @"";
    song.audioURL = [dict[@"audioURL"] description] ?: @"";
    song.videoURL = [dict[@"videoURL"] description] ?: @"";
    song.lyricURL = [dict[@"lyricURL"] description] ?: @"";
    song.sourceId = [dict[@"sourceId"] description] ?: @"";
    song.sourceName = [dict[@"sourceName"] description] ?: @"";
    song.sourceType = [dict[@"sourceType"] description] ?: @"";
    song.isVideo = [dict[@"isVideo"] boolValue];
    song.extraHash = [dict[@"extraHash"] description] ?: @"";
    return song;
}

@end
