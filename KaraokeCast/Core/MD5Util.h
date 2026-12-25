//
//  MD5Util.h
//  KaraokeCast
//
//  铁律：大文件必须流式分块计算 MD5，绝不整文件读入内存。
//

#import <Foundation/Foundation.h>

@interface MD5Util : NSObject

/// 流式读取文件计算 MD5（256KB 分块），失败返回 nil
+ (NSString *)md5OfFileAtPath:(NSString *)path;
+ (NSString *)md5OfData:(NSData *)data;
+ (NSString *)md5OfString:(NSString *)string;

@end
