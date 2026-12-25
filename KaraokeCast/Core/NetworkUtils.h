//
//  NetworkUtils.h
//  KaraokeCast
//

#import <Foundation/Foundation.h>

@interface NetworkUtils : NSObject

/// 本机 Wi-Fi 局域网 IPv4 地址（优先 en0），取不到时返回 127.0.0.1
+ (NSString *)localIPv4Address;

/// 严格 URL Query 值编码（仅保留字母数字与 -._~）
+ (NSString *)urlEncode:(NSString *)string;

/// 字节数 → 可读字符串（如 "1.23 GB"）
+ (NSString *)formatBytes:(long long)bytes;

/// 秒数 → "mm:ss"（超过 1 小时为 "h:mm:ss"）
+ (NSString *)formatDuration:(NSTimeInterval)seconds;

@end
