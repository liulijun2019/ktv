//
//  SSDPDiscovery.h
//  KaraokeCast
//
//  SSDP 组播发现 DLNA MediaRenderer（需求文档 4.4.2）：
//  M-SEARCH → 239.255.255.250:1900 → 解析 LOCATION → 拉取设备描述 XML → 提取 AVTransport controlURL
//

#import <Foundation/Foundation.h>
#import "DLNADevice.h"

typedef void (^SSDPDiscoveryCompletion)(NSArray<DLNADevice *> *devices);

@interface SSDPDiscovery : NSObject

/// 异步发现；completion 在主线程回调（未发现设备时返回空数组）
+ (void)discoverWithTimeout:(NSTimeInterval)timeout completion:(SSDPDiscoveryCompletion)completion;

@end
