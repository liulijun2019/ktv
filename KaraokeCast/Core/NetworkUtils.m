//
//  NetworkUtils.m
//  KaraokeCast
//

#import "NetworkUtils.h"
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <sys/socket.h>
#include <math.h>

@implementation NetworkUtils

+ (NSString *)localIPv4Address {
    NSString *fallback = nil;
    NSString *best = nil;
    struct ifaddrs *interfaces = NULL;
    if (getifaddrs(&interfaces) == 0) {
        for (struct ifaddrs *addr = interfaces; addr != NULL; addr = addr->ifa_next) {
            if (addr->ifa_addr == NULL || addr->ifa_addr->sa_family != AF_INET) {
                continue;
            }
            if ((addr->ifa_flags & IFF_UP) == 0 || (addr->ifa_flags & IFF_LOOPBACK) != 0) {
                continue;
            }
            char buf[INET_ADDRSTRLEN] = {0};
            struct sockaddr_in *sin = (struct sockaddr_in *)addr->ifa_addr;
            if (inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf)) == NULL) {
                continue;
            }
            NSString *ip = [NSString stringWithUTF8String:buf];
            if (ip.length == 0) {
                continue;
            }
            NSString *name = addr->ifa_name ? [NSString stringWithUTF8String:addr->ifa_name] : @"";
            // 跳过点对点接口（蜂窝网络 pdp_ip*），投屏需要局域网
            if ([name hasPrefix:@"pdp_ip"]) {
                continue;
            }
            if ([name isEqualToString:@"en0"]) {
                best = ip;
                break;
            }
            if (fallback == nil && [ip hasPrefix:@"192.168."]) {
                fallback = ip;
            } else if (fallback == nil) {
                fallback = ip;
            }
        }
        freeifaddrs(interfaces);
    }
    return best ?: (fallback ?: @"127.0.0.1");
}

+ (NSString *)urlEncode:(NSString *)string {
    if (string.length == 0) {
        return @"";
    }
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"];
    return [string stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

+ (NSString *)formatBytes:(long long)bytes {
    if (bytes < 0) {
        return @"0 B";
    }
    if (bytes < 1024) {
        return [NSString stringWithFormat:@"%lld B", bytes];
    }
    double value = (double)bytes;
    NSArray *units = @[@"KB", @"MB", @"GB", @"TB"];
    NSInteger idx = -1;
    do {
        value /= 1024.0;
        idx++;
    } while (value >= 1024.0 && idx < (NSInteger)units.count - 1);
    return [NSString stringWithFormat:@"%.2f %@", value, units[idx]];
}

+ (NSString *)formatDuration:(NSTimeInterval)seconds {
    if (seconds < 0 || isnan(seconds) || isinf(seconds)) {
        seconds = 0;
    }
    NSInteger total = (NSInteger)llround(seconds);
    NSInteger h = total / 3600;
    NSInteger m = (total % 3600) / 60;
    NSInteger s = total % 60;
    if (h > 0) {
        return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)h, (long)m, (long)s];
    }
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)m, (long)s];
}

@end
