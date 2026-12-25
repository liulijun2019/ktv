//
//  LyricsParser.h
//  KaraokeCast
//
//  LRC 歌词解析：支持一行多时间戳、[offset:ms] 偏移、自动识别 UTF-8 / GB18030 编码。
//

#import <Foundation/Foundation.h>

@interface LyricLine : NSObject

@property (nonatomic, assign) NSTimeInterval time; // 秒
@property (nonatomic, copy) NSString *text;

+ (instancetype)lineWithTime:(NSTimeInterval)time text:(NSString *)text;

@end

@interface LyricsParser : NSObject

/// 解析 LRC 文本 → 按时间升序排列的歌词行（元数据行与空行被过滤）
+ (NSArray<LyricLine *> *)parseLRC:(NSString *)lrcText;

/// 读取 .lrc 文件（UTF-8 失败时按 GB18030 解码）
+ (NSArray<LyricLine *> *)parseLRCFileAtPath:(NSString *)path;

/// "mm:ss.xx" / "mm:ss" 时间戳内容 → 秒；非法返回 -1
+ (NSTimeInterval)secondsFromTimestampInner:(NSString *)inner;

@end
