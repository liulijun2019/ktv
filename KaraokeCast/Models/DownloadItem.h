//
//  DownloadItem.h
//  KaraokeCast
//
//  下载队列条目（持久化到 DownloadsManager/queue.json）。
//

#import <Foundation/Foundation.h>
#import "OnlineSong.h"
#import "APISource.h"

typedef NS_ENUM(NSInteger, DownloadItemStatus) {
    DownloadItemStatusQueued = 0,   // 排队中
    DownloadItemStatusDownloading,  // 下载中
    DownloadItemStatusPaused,       // 已暂停（可继续 / 断点续传）
    DownloadItemStatusCompleted,    // 已完成（已入库）
    DownloadItemStatusFailed,       // 失败
};

@interface DownloadItem : NSObject

@property (nonatomic, copy) NSString *itemId;
@property (nonatomic, strong) OnlineSong *song;
@property (nonatomic, strong) APISource *source;
@property (nonatomic, assign) BOOL isVideo;
@property (nonatomic, assign) BOOL isAccompaniment;
@property (nonatomic, copy) NSString *kindFolder;          // "vocal" / "inst"
@property (nonatomic, copy) NSString *mediaURL;            // 解析后的直链
@property (nonatomic, copy) NSString *fileExtension;       // mp3 / mp4 / mkv ...
@property (nonatomic, copy) NSString *destRelativePath;    // 如 "inst/周杰伦 - 晴天.mp3"
@property (nonatomic, assign) DownloadItemStatus status;
@property (nonatomic, assign) long long totalBytesWritten;
@property (nonatomic, assign) long long totalBytesExpected;
@property (nonatomic, assign) unsigned long taskIdentifier; // NSURLSessionTask.taskIdentifier，运行时使用
@property (nonatomic, assign) BOOL hasResumeData;           // 沙盒中是否存有 {itemId}.resume
@property (nonatomic, copy) NSString *errorMessage;
@property (nonatomic, assign) NSTimeInterval createdAt;

- (double)progress;                 // 0.0 ~ 1.0，未知总量时返回 0
- (NSString *)statusText;
- (NSString *)kindDisplayName;      // 如 "视频·伴奏" / "音频·原唱"
- (NSString *)resumeDataPath;

- (NSDictionary *)dictionaryRepresentation;
+ (instancetype)itemWithDictionary:(NSDictionary *)dict;
+ (NSString *)statusDisplayName:(DownloadItemStatus)status;

@end
