//
//  HTTPServer.h
//  KaraokeCast
//
//  内置 DLNA HTTP Server（需求文档 4.4.3，纯原生 POSIX socket + GCD，零依赖）：
//  - 支持 GET / HEAD、Range（bytes=start-end / start- / -suffix）→ 206 Partial Content
//  - DLNA 响应头：transferMode.dlna.org / contentFeatures.dlna.org / realTimeInfo.dlna.org
//  - 流式发送（256KB 分块 pread + send），绝不把文件读入内存
//  - URL：http://<ip>:<port>/{vocal|inst|lrc|covers}/<文件名>
//

#import <Foundation/Foundation.h>

@interface HTTPServer : NSObject

@property (nonatomic, readonly) uint16_t port;
@property (nonatomic, readonly, getter=isRunning) BOOL running;

/// 启动：优先 8080，被占用时依次尝试 8081~8090，最后取系统分配端口
- (BOOL)start;
- (void)stop;

/// 本机局域网访问基地址，如 http://192.168.1.20:8080
- (NSString *)baseURLString;

@end
