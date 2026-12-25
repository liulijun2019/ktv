//
//  HTTPServer.m
//  KaraokeCast
//

#import "HTTPServer.h"
#import "AppPaths.h"
#import "NetworkUtils.h"

#include <sys/types.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <string.h>
#include <stdlib.h>

static const size_t kHeaderBufferSize = 32 * 1024;
static const size_t kSendChunkSize = 256 * 1024;

static BOOL sendAllBytes(int fd, const void *data, size_t len) {
    const char *ptr = (const char *)data;
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = send(fd, ptr + sent, len - sent, 0);
        if (n > 0) {
            sent += (size_t)n;
            continue;
        }
        if (n < 0 && errno == EINTR) {
            continue;
        }
        // EAGAIN/EWOULDBLOCK（发送超时）或其他错误
        return NO;
    }
    return YES;
}

static BOOL sendString(int fd, NSString *string) {
    if (string.length == 0) {
        return YES;
    }
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) {
        return NO;
    }
    return sendAllBytes(fd, data.bytes, data.length);
}

static void sendSimpleResponse(int fd, int code, NSString *reason) {
    NSString *body = [NSString stringWithFormat:@"%d %@\n", code, reason ?: @""];
    NSData *bodyData = [body dataUsingEncoding:NSUTF8StringEncoding];
    NSString *head = [NSString stringWithFormat:
                      @"HTTP/1.1 %d %@\r\n"
                      @"Server: KaraokeCast\r\n"
                      @"Content-Type: text/plain; charset=utf-8\r\n"
                      @"Content-Length: %lu\r\n"
                      @"Connection: close\r\n"
                      @"\r\n",
                      code, reason ?: @"", (unsigned long)bodyData.length];
    if (sendString(fd, head)) {
        sendAllBytes(fd, bodyData.bytes, bodyData.length);
    }
}

static NSString *httpDateString(void) {
    static NSDateFormatter *formatter = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        formatter = [[NSDateFormatter alloc] init];
        formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"GMT"];
        formatter.dateFormat = @"EEE, dd MMM yyyy HH:mm:ss 'GMT'";
    });
    return [formatter stringFromDate:[NSDate date]];
}

@interface HTTPServer ()
@property (nonatomic, assign) int listenFd;
@property (nonatomic, assign) uint16_t port;
@property (nonatomic, assign, getter=isRunning) BOOL running;
@property (nonatomic, strong) dispatch_queue_t acceptQueue;
@end

@implementation HTTPServer

- (instancetype)init {
    self = [super init];
    if (self) {
        _listenFd = -1;
        _port = 0;
    }
    return self;
}

- (void)dealloc {
    [self stop];
}

- (BOOL)start {
    if (self.running) {
        return YES;
    }
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        NSLog(@"[HTTP] socket() failed: %s", strerror(errno));
        return NO;
    }
    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_ANY);

    BOOL bound = NO;
    for (int p = 8080; p <= 8090; p++) {
        addr.sin_port = htons((uint16_t)p);
        if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0) {
            bound = YES;
            break;
        }
    }
    if (!bound) {
        addr.sin_port = htons(0); // 系统分配临时端口
        if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0) {
            bound = YES;
        }
    }
    if (!bound) {
        NSLog(@"[HTTP] bind() failed: %s", strerror(errno));
        close(fd);
        return NO;
    }
    if (listen(fd, 16) != 0) {
        NSLog(@"[HTTP] listen() failed: %s", strerror(errno));
        close(fd);
        return NO;
    }
    socklen_t len = sizeof(addr);
    if (getsockname(fd, (struct sockaddr *)&addr, &len) != 0) {
        close(fd);
        return NO;
    }
    self.listenFd = fd;
    self.port = ntohs(addr.sin_port);
    self.running = YES;
    self.acceptQueue = dispatch_queue_create("com.karaoke.http.accept", DISPATCH_QUEUE_SERIAL);
    dispatch_async(self.acceptQueue, ^{
        [self acceptLoop];
    });
    NSLog(@"[HTTP] DLNA media server started on port %u", (unsigned)self.port);
    return YES;
}

- (void)stop {
    if (!self.running && self.listenFd < 0) {
        return;
    }
    self.running = NO;
    int fd = self.listenFd;
    self.listenFd = -1;
    if (fd >= 0) {
        shutdown(fd, SHUT_RDWR);
        close(fd);
    }
}

- (NSString *)baseURLString {
    return [NSString stringWithFormat:@"http://%@:%u", [NetworkUtils localIPv4Address], (unsigned)self.port];
}

#pragma mark - Accept loop

- (void)acceptLoop {
    while (self.running) {
        int fd = self.listenFd;
        if (fd < 0) {
            break;
        }
        struct sockaddr_in clientAddr;
        socklen_t clientLen = sizeof(clientAddr);
        int clientFd = accept(fd, (struct sockaddr *)&clientAddr, &clientLen);
        if (clientFd < 0) {
            if (errno == EINTR) {
                continue;
            }
            if (!self.running || errno == EBADF || errno == EINVAL) {
                break;
            }
            if (errno == ECONNABORTED || errno == EAGAIN || errno == EWOULDBLOCK) {
                continue;
            }
            usleep(20000);
            continue;
        }
        // 防止向已关闭连接写数据时进程被 SIGPIPE 杀死
        int one = 1;
        setsockopt(clientFd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
        struct timeval rcvTimeout = {10, 0};
        setsockopt(clientFd, SOL_SOCKET, SO_RCVTIMEO, &rcvTimeout, sizeof(rcvTimeout));
        struct timeval sndTimeout = {30, 0};
        setsockopt(clientFd, SOL_SOCKET, SO_SNDTIMEO, &sndTimeout, sizeof(sndTimeout));

        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self handleClient:clientFd];
        });
    }
}

#pragma mark - Connection handling

- (void)handleClient:(int)fd {
    char *headerBuf = (char *)malloc(kHeaderBufferSize);
    if (!headerBuf) {
        close(fd);
        return;
    }
    size_t total = 0;
    size_t headerEnd = 0;
    BOOL found = NO;
    while (total < kHeaderBufferSize - 1) {
        ssize_t n = recv(fd, headerBuf + total, kHeaderBufferSize - 1 - total, 0);
        if (n <= 0) {
            break;
        }
        size_t searchFrom = total > (size_t)n + 3 ? total - (size_t)n - 3 : 0;
        total += (size_t)n;
        headerBuf[total] = '\0';
        for (size_t i = searchFrom; i + 3 < total; i++) {
            if (headerBuf[i] == '\r' && headerBuf[i + 1] == '\n' && headerBuf[i + 2] == '\r' && headerBuf[i + 3] == '\n') {
                headerEnd = i + 4;
                found = YES;
                break;
            }
        }
        if (found) {
            break;
        }
    }
    if (!found) {
        sendSimpleResponse(fd, 400, @"Bad Request");
        free(headerBuf);
        close(fd);
        return;
    }
    NSString *headerText = [[NSString alloc] initWithBytes:headerBuf length:headerEnd encoding:NSUTF8StringEncoding];
    if (headerText.length == 0) {
        headerText = [[NSString alloc] initWithBytes:headerBuf length:headerEnd encoding:NSISOLatin1StringEncoding];
    }
    free(headerBuf);
    if (headerText.length == 0) {
        sendSimpleResponse(fd, 400, @"Bad Request");
        close(fd);
        return;
    }
    [self processRequestHeader:headerText clientFd:fd];
    close(fd);
}

- (void)processRequestHeader:(NSString *)headerText clientFd:(int)fd {
    NSArray<NSString *> *lines = [headerText componentsSeparatedByString:@"\r\n"];
    if (lines.count == 0) {
        sendSimpleResponse(fd, 400, @"Bad Request");
        return;
    }
    NSArray<NSString *> *parts = [lines[0] componentsSeparatedByString:@" "];
    if (parts.count < 2) {
        sendSimpleResponse(fd, 400, @"Bad Request");
        return;
    }
    NSString *method = [parts[0] uppercaseString];
    NSString *target = parts[1];

    NSMutableDictionary<NSString *, NSString *> *headers = [NSMutableDictionary dictionary];
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *line = lines[i];
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound) {
            continue;
        }
        NSString *key = [[line substringToIndex:colon.location] lowercaseString];
        NSString *value = [[line substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if (key.length > 0) {
            headers[key] = value;
        }
    }

    BOOL isHead = [method isEqualToString:@"HEAD"];
    if (!isHead && ![method isEqualToString:@"GET"]) {
        const char *resp = "HTTP/1.1 405 Method Not Allowed\r\nAllow: GET, HEAD\r\nConnection: close\r\nContent-Length: 0\r\n\r\n";
        sendAllBytes(fd, resp, strlen(resp));
        return;
    }

    // 去掉 query，解码 percent-encoding；兼容代理风格请求行（GET http://host:port/path HTTP/1.1）
    NSString *path = target;
    if ([path hasPrefix:@"http://"] || [path hasPrefix:@"https://"]) {
        NSURL *absoluteURL = [NSURL URLWithString:target];
        if (absoluteURL.path.length > 0) {
            path = absoluteURL.path;
        }
    } else {
        NSRange q = [path rangeOfString:@"?"];
        if (q.location != NSNotFound) {
            path = [path substringToIndex:q.location];
        }
    }
    NSString *decoded = [path stringByRemovingPercentEncoding] ?: path;

    if ([decoded isEqualToString:@"/"] || decoded.length == 0) {
        NSString *body = @"KaraokeCast DLNA Media Server\n";
        NSData *bodyData = [body dataUsingEncoding:NSUTF8StringEncoding];
        NSString *head = [NSString stringWithFormat:
                          @"HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: %lu\r\nConnection: close\r\n\r\n",
                          (unsigned long)bodyData.length];
        sendString(fd, head);
        if (!isHead) {
            sendAllBytes(fd, bodyData.bytes, bodyData.length);
        }
        return;
    }

    // 仅允许访问 Documents 下 vocal / inst / lrc / covers 四个目录中的文件（防目录穿越）
    NSString *rel = [decoded hasPrefix:@"/"] ? [decoded substringFromIndex:1] : decoded;
    NSArray<NSString *> *comps = [rel componentsSeparatedByString:@"/"];
    BOOL valid = (comps.count == 2)
        && ([comps[0] isEqualToString:@"vocal"] || [comps[0] isEqualToString:@"inst"]
            || [comps[0] isEqualToString:@"lrc"] || [comps[0] isEqualToString:@"covers"])
        && comps[1].length > 0
        && ![comps[1] isEqualToString:@".."];
    if (!valid) {
        sendSimpleResponse(fd, 404, @"Not Found");
        return;
    }
    NSString *abs = [AppPaths absolutePathForRelative:rel];
    NSString *docsPrefix = [[[AppPaths documentsPath] stringByStandardizingPath] stringByAppendingString:@"/"];
    NSString *std = [abs stringByStandardizingPath];
    if (std.length == 0 || ![std hasPrefix:docsPrefix]) {
        sendSimpleResponse(fd, 404, @"Not Found");
        return;
    }
    struct stat st;
    if (stat([std fileSystemRepresentation], &st) != 0 || !S_ISREG(st.st_mode)) {
        sendSimpleResponse(fd, 404, @"Not Found");
        return;
    }
    off_t total = st.st_size;

    // ---------- Range 解析 ----------
    off_t start = 0;
    off_t end = total > 0 ? total - 1 : 0;
    BOOL partial = NO;
    BOOL rangeInvalid = NO;
    NSString *rangeHeader = headers[@"range"];
    if (rangeHeader.length > 0) {
        NSRange bytesRange = [rangeHeader rangeOfString:@"bytes=" options:NSCaseInsensitiveSearch];
        if (bytesRange.location != NSNotFound) {
            NSString *spec = [[rangeHeader substringFromIndex:bytesRange.location + bytesRange.length] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSRange comma = [spec rangeOfString:@","];
            if (comma.location != NSNotFound) {
                spec = [spec substringToIndex:comma.location]; // 多段 Range 只取第一段
            }
            NSRange dash = [spec rangeOfString:@"-"];
            if (dash.location != NSNotFound) {
                NSString *startStr = [[spec substringToIndex:dash.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                NSString *endStr = [[spec substringFromIndex:dash.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                if (startStr.length == 0 && endStr.length > 0) {
                    // bytes=-N：最后 N 字节
                    long long suffix = [endStr longLongValue];
                    if (suffix > 0 && total > 0) {
                        start = (off_t)(total > suffix ? total - suffix : 0);
                        end = total - 1;
                        partial = YES;
                    } else {
                        rangeInvalid = YES;
                    }
                } else if (startStr.length > 0) {
                    long long s = [startStr longLongValue];
                    long long e = endStr.length > 0 ? [endStr longLongValue] : (long long)(total - 1);
                    if (total == 0 || s < 0 || s >= (long long)total || e < s) {
                        rangeInvalid = YES;
                    } else {
                        if (e > (long long)(total - 1)) {
                            e = (long long)(total - 1);
                        }
                        start = (off_t)s;
                        end = (off_t)e;
                        partial = YES;
                    }
                } else {
                    rangeInvalid = YES;
                }
            } else {
                rangeInvalid = YES;
            }
        } else {
            rangeInvalid = YES;
        }
    }
    if (rangeInvalid) {
        NSString *resp = [NSString stringWithFormat:
                          @"HTTP/1.1 416 Range Not Satisfiable\r\n"
                          @"Content-Range: bytes */%lld\r\n"
                          @"Connection: close\r\n"
                          @"Content-Length: 0\r\n\r\n", (long long)total];
        sendString(fd, resp);
        return;
    }

    long long contentLength = total > 0 ? (long long)(end - start + 1) : 0;
    NSString *mime = [AppPaths mimeTypeForPath:std];
    NSString *statusLine = partial ? @"HTTP/1.1 206 Partial Content" : @"HTTP/1.1 200 OK";

    NSMutableString *response = [NSMutableString string];
    [response appendFormat:@"%@\r\n", statusLine];
    [response appendString:@"Server: Darwin/17.0 UPnP/1.0 KaraokeCast/1.0 DLNADOC/1.50\r\n"];
    [response appendFormat:@"Date: %@\r\n", httpDateString()];
    [response appendFormat:@"Content-Type: %@\r\n", mime];
    [response appendFormat:@"Content-Length: %lld\r\n", contentLength];
    [response appendString:@"Accept-Ranges: bytes\r\n"];
    if (partial) {
        [response appendFormat:@"Content-Range: bytes %lld-%lld/%lld\r\n", (long long)start, (long long)end, (long long)total];
    }
    [response appendString:@"Connection: close\r\n"];
    // 需求文档 4.4.3：DLNA 必须返回的响应头
    [response appendString:@"transferMode.dlna.org: Streaming\r\n"];
    [response appendString:@"contentFeatures.dlna.org: DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\n"];
    [response appendString:@"realTimeInfo.dlna.org: DLNA.ORG_TLAG=*\r\n"];
    [response appendString:@"\r\n"];

    if (!sendString(fd, response)) {
        return;
    }
    if (isHead || contentLength == 0) {
        return;
    }

    // ---------- 流式发送文件区间 ----------
    int fileFd = open([std fileSystemRepresentation], O_RDONLY);
    if (fileFd < 0) {
        return;
    }
    char *buf = (char *)malloc(kSendChunkSize);
    if (!buf) {
        close(fileFd);
        return;
    }
    off_t offset = start;
    long long remaining = contentLength;
    while (remaining > 0 && self.running) {
        size_t want = remaining > (long long)kSendChunkSize ? kSendChunkSize : (size_t)remaining;
        ssize_t n = pread(fileFd, buf, want, offset);
        if (n < 0) {
            if (errno == EINTR) {
                continue;
            }
            break;
        }
        if (n == 0) {
            break;
        }
        if (!sendAllBytes(fd, buf, (size_t)n)) {
            break;
        }
        offset += n;
        remaining -= n;
    }
    free(buf);
    close(fileFd);
}

@end
