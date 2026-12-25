//
//  SSDPDiscovery.m
//  KaraokeCast
//

#import "SSDPDiscovery.h"

#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <errno.h>
#include <poll.h>
#include <string.h>

static NSString * const kSSDPAddress = @"239.255.255.250";
static const uint16_t kSSDPPort = 1900;

@implementation SSDPDiscovery

+ (void)discoverWithTimeout:(NSTimeInterval)timeout completion:(SSDPDiscoveryCompletion)completion {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray<NSString *> *locations = [self sendSearchAndCollectLocations:(timeout > 0 ? timeout : 4.0)];
        NSArray<DLNADevice *> *devices = [self fetchDevicesForLocations:locations timeout:5.0];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                completion(devices ?: @[]);
            }
        });
    });
}

+ (NSDictionary<NSString *, NSString *> *)parseHeaders:(NSString *)response {
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    NSArray *lines = [response componentsSeparatedByString:@"\r\n"];
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *line = lines[i];
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound) {
            continue;
        }
        NSString *key = [[line substringToIndex:colon.location] lowercaseString];
        NSString *value = [[line substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (key.length > 0 && value.length > 0) {
            headers[key] = value;
        }
    }
    return headers;
}

+ (NSArray<NSString *> *)sendSearchAndCollectLocations:(NSTimeInterval)timeout {
    NSString *request =
        @"M-SEARCH * HTTP/1.1\r\n"
        @"HOST: 239.255.255.250:1900\r\n"
        @"MAN: \"ssdp:discover\"\r\n"
        @"MX: 3\r\n"
        @"ST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n"
        @"\r\n";
    NSData *requestData = [request dataUsingEncoding:NSUTF8StringEncoding];

    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) {
        return @[];
    }
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, sizeof(on));
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));
    unsigned char ttl = 4;
    setsockopt(fd, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, sizeof(ttl));

    struct sockaddr_in dest;
    memset(&dest, 0, sizeof(dest));
    dest.sin_family = AF_INET;
    dest.sin_port = htons(kSSDPPort);
    inet_pton(AF_INET, kSSDPAddress.UTF8String, &dest.sin_addr);

    NSMutableArray<NSString *> *locations = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
    NSDate *nextSend = [NSDate date];
    int sendCount = 0;
    char buf[4096];

    while (YES) {
        if ([deadline timeIntervalSinceNow] <= 0) {
            break;
        }
        NSDate *now = [NSDate date];
        if (sendCount < 3 && [now compare:nextSend] != NSOrderedAscending) {
            sendto(fd, requestData.bytes, requestData.length, 0, (struct sockaddr *)&dest, sizeof(dest));
            sendCount++;
            nextSend = [now dateByAddingTimeInterval:1.0];
        }
        NSTimeInterval waitSeconds = [nextSend timeIntervalSinceNow];
        if (waitSeconds < 0) {
            waitSeconds = 0;
        }
        if (waitSeconds > 0.25) {
            waitSeconds = 0.25;
        }
        int waitMs = (int)(waitSeconds * 1000.0);
        if (waitMs <= 0) {
            waitMs = 1;
        }
        struct pollfd pfd;
        pfd.fd = fd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int pr = poll(&pfd, 1, waitMs);
        if (pr <= 0) {
            continue;
        }
        struct sockaddr_in from;
        socklen_t fromLen = sizeof(from);
        ssize_t n = recvfrom(fd, buf, sizeof(buf) - 1, 0, (struct sockaddr *)&from, &fromLen);
        if (n <= 0) {
            continue;
        }
        buf[n] = '\0';
        NSString *response = [[NSString alloc] initWithBytes:buf length:(NSUInteger)n encoding:NSISOLatin1StringEncoding];
        if (response.length == 0) {
            continue;
        }
        NSDictionary *headers = [self parseHeaders:response];
        NSString *location = headers[@"location"];
        if (location.length > 0 && ![seen containsObject:location]) {
            [seen addObject:location];
            [locations addObject:location];
        }
    }
    close(fd);
    return locations;
}

+ (NSArray<DLNADevice *> *)fetchDevicesForLocations:(NSArray<NSString *> *)locations timeout:(NSTimeInterval)timeout {
    if (locations.count == 0) {
        return @[];
    }
    NSURLSessionConfiguration *config = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    config.timeoutIntervalForRequest = timeout;
    config.timeoutIntervalForResource = timeout + 2;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config];
    dispatch_group_t group = dispatch_group_create();
    NSMutableArray<DLNADevice *> *devices = [NSMutableArray array];
    NSMutableSet<NSString *> *seenUDN = [NSMutableSet set];

    for (NSString *location in locations) {
        NSURL *url = [NSURL URLWithString:location];
        if (!url) {
            continue;
        }
        dispatch_group_enter(group);
        NSURLSessionDataTask *task = [session dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (!error && data.length > 0) {
                DLNADevice *device = [DLNADevice deviceFromDescriptionData:data location:location];
                if (device) {
                    @synchronized (devices) {
                        NSString *key = device.udn.length > 0 ? device.udn : location;
                        if (![seenUDN containsObject:key]) {
                            [seenUDN addObject:key];
                            [devices addObject:device];
                        }
                    }
                }
            }
            dispatch_group_leave(group);
        }];
        [task resume];
    }
    dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, (int64_t)((timeout + 1.0) * NSEC_PER_SEC)));
    [session finishTasksAndInvalidate];

    @synchronized (devices) {
        return [devices sortedArrayUsingComparator:^NSComparisonResult(DLNADevice *a, DLNADevice *b) {
            return [[a displayName] localizedCaseInsensitiveCompare:[b displayName]];
        }];
    }
}

@end
