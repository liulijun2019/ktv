//
//  AppPaths.h
//  KaraokeCast
//
//  沙盒目录约定（见需求文档 4.1.1）：
//  Documents/
//    ├── vocal/          原唱视频/音频
//    ├── inst/           伴奏视频/音频
//    ├── lrc/            歌词文件（.lrc）
//    ├── covers/         封面图（.jpg）
//    └── karaoke.db      SQLite 数据库
//

#import <Foundation/Foundation.h>

@interface AppPaths : NSObject

+ (NSString *)documentsPath;
+ (NSString *)vocalDir;
+ (NSString *)instDir;
+ (NSString *)lrcDir;
+ (NSString *)coversDir;
/// Library/Application Support/DownloadManager，用于持久化下载队列与 resumeData
+ (NSString *)downloadsDir;

/// 创建上述所有目录（App 启动时调用一次）
+ (void)prepareDirectories;

/// 相对路径（如 "vocal/晴天.mp4"）→ 绝对路径
+ (NSString *)absolutePathForRelative:(NSString *)relative;
/// 绝对路径 → 相对 Documents 的路径；不在 Documents 下时返回 nil
+ (NSString *)relativePathForAbsolute:(NSString *)absolute;

/// 根据扩展名返回 Content-Type（供内置 HTTP Server / DLNA 使用）
+ (NSString *)mimeTypeForPath:(NSString *)path;

+ (BOOL)isVideoExtension:(NSString *)ext;
+ (BOOL)isAudioExtension:(NSString *)ext;
+ (BOOL)isMediaExtension:(NSString *)ext;

@end
