//
//  DownloadItem.m
//  KaraokeCast
//

#import "DownloadItem.h"
#import "AppPaths.h"
#import "NetworkUtils.h"

@implementation DownloadItem

- (double)progress {
    if (self.status == DownloadItemStatusCompleted) {
        return 1.0;
    }
    if (self.totalBytesExpected <= 0 || self.totalBytesWritten <= 0) {
        return 0.0;
    }
    double p = (double)self.totalBytesWritten / (double)self.totalBytesExpected;
    if (p < 0) p = 0;
    if (p > 1) p = 1;
    return p;
}

- (NSString *)statusText {
    switch (self.status) {
        case DownloadItemStatusQueued:
            return @"排队中";
        case DownloadItemStatusDownloading:
            if (self.totalBytesExpected > 0) {
                return [NSString stringWithFormat:@"下载中 %.0f%%", self.progress * 100.0];
            }
            return @"下载中…";
        case DownloadItemStatusPaused:
            return self.hasResumeData ? @"已暂停（可断点续传）" : @"已暂停";
        case DownloadItemStatusCompleted:
            return @"已完成";
        case DownloadItemStatusFailed:
            return self.errorMessage.length > 0 ? [NSString stringWithFormat:@"失败：%@", self.errorMessage] : @"失败";
    }
    return @"";
}

- (NSString *)kindDisplayName {
    NSString *media = self.isVideo ? @"视频" : @"音频";
    NSString *role = self.isAccompaniment ? @"伴奏" : @"原唱";
    return [NSString stringWithFormat:@"%@·%@", media, role];
}

- (NSString *)resumeDataPath {
    return [[AppPaths downloadsDir] stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.resume", self.itemId]];
}

- (NSDictionary *)dictionaryRepresentation {
    return @{
             @"itemId": self.itemId ?: @"",
             @"song": [self.song dictionaryRepresentation] ?: @{},
             @"source": [self.source dictionaryRepresentation] ?: @{},
             @"isVideo": @(self.isVideo),
             @"isAccompaniment": @(self.isAccompaniment),
             @"kindFolder": self.kindFolder ?: @"vocal",
             @"mediaURL": self.mediaURL ?: @"",
             @"fileExtension": self.fileExtension ?: @"",
             @"destRelativePath": self.destRelativePath ?: @"",
             @"status": @(self.status),
             @"totalBytesWritten": @(self.totalBytesWritten),
             @"totalBytesExpected": @(self.totalBytesExpected),
             @"hasResumeData": @(self.hasResumeData),
             @"errorMessage": self.errorMessage ?: @"",
             @"createdAt": @(self.createdAt),
             };
}

+ (instancetype)itemWithDictionary:(NSDictionary *)dict {
    DownloadItem *item = [[DownloadItem alloc] init];
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return item;
    }
    item.itemId = [dict[@"itemId"] description] ?: [[NSUUID UUID] UUIDString];
    item.song = [OnlineSong songWithDictionary:dict[@"song"]];
    item.source = [APISource sourceWithDictionary:dict[@"source"]];
    item.isVideo = [dict[@"isVideo"] boolValue];
    item.isAccompaniment = [dict[@"isAccompaniment"] boolValue];
    item.kindFolder = [dict[@"kindFolder"] description] ?: @"vocal";
    item.mediaURL = [dict[@"mediaURL"] description] ?: @"";
    item.fileExtension = [dict[@"fileExtension"] description] ?: @"";
    item.destRelativePath = [dict[@"destRelativePath"] description] ?: @"";
    item.status = (DownloadItemStatus)[dict[@"status"] integerValue];
    item.totalBytesWritten = [dict[@"totalBytesWritten"] longLongValue];
    item.totalBytesExpected = [dict[@"totalBytesExpected"] longLongValue];
    item.hasResumeData = [dict[@"hasResumeData"] boolValue];
    item.errorMessage = [dict[@"errorMessage"] description] ?: @"";
    item.createdAt = [dict[@"createdAt"] doubleValue];
    return item;
}

+ (NSString *)statusDisplayName:(DownloadItemStatus)status {
    switch (status) {
        case DownloadItemStatusQueued: return @"排队中";
        case DownloadItemStatusDownloading: return @"下载中";
        case DownloadItemStatusPaused: return @"已暂停";
        case DownloadItemStatusCompleted: return @"已完成";
        case DownloadItemStatusFailed: return @"失败";
    }
    return @"";
}

@end
