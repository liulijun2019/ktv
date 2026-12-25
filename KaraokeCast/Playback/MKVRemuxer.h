//
//  MKVRemuxer.h
//  KaraokeCast
//
//  MKV(Matroska) → MP4 无损重封装（不转码）：
//  解析 EBML/Matroska 结构，提取 H.264 视频轨（V_MPEG4/ISO/AVC）与 AAC 音频轨（A_AAC），
//  按 MP4/ISO BMFF 重新封装为 .mp4，供系统 AVPlayer 本机播放（酷狗 MV 下载的 mkv 用）。
//  仅支持 H.264 + AAC；其它编码（如 HEVC）会返回错误，提示改用投屏。
//

#import <Foundation/Foundation.h>

@interface MKVRemuxer : NSObject

/// 同步执行重封裝（请在后台线程调用）。成功返回 YES，mp4 写到指定路径。
/// 注意：如果目标路径已存在会覆盖；失败时不会留下半成品文件。
+ (BOOL)remuxMKVAtPath:(NSString *)mkvPath toMP4AtPath:(NSString *)mp4Path error:(NSError **)errorOut;

/// 生成给用户看的中文错误
+ (NSError *)errorWithMessage:(NSString *)message;

@end
