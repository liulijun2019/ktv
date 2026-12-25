//
//  MD5Util.m
//  KaraokeCast
//

#import "MD5Util.h"
#import <CommonCrypto/CommonCrypto.h>

static const size_t kMD5ChunkSize = 256 * 1024;

@implementation MD5Util

+ (NSString *)md5OfFileAtPath:(NSString *)path {
    if (path.length == 0) {
        return nil;
    }
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!handle) {
        return nil;
    }
    CC_MD5_CTX ctx;
    CC_MD5_Init(&ctx);
    @try {
        while (YES) {
            @autoreleasepool {
                NSData *chunk = [handle readDataOfLength:kMD5ChunkSize];
                if (chunk.length == 0) {
                    break;
                }
                CC_MD5_Update(&ctx, chunk.bytes, (CC_LONG)chunk.length);
            }
        }
    } @catch (NSException *exception) {
        [handle closeFile];
        return nil;
    }
    [handle closeFile];
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    CC_MD5_Final(digest, &ctx);
    NSMutableString *result = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) {
        [result appendFormat:@"%02x", digest[i]];
    }
    return result;
}

+ (NSString *)md5OfData:(NSData *)data {
    if (!data) {
        return nil;
    }
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    CC_MD5(data.bytes, (CC_LONG)data.length, digest);
    NSMutableString *result = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) {
        [result appendFormat:@"%02x", digest[i]];
    }
    return result;
}

+ (NSString *)md5OfString:(NSString *)string {
    if (!string) {
        return nil;
    }
    return [self md5OfData:[string dataUsingEncoding:NSUTF8StringEncoding]];
}

@end
