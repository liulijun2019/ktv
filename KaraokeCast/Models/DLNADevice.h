//
//  DLNADevice.h
//  KaraokeCast
//
//  SSDP 发现的 DLNA/UPnP MediaRenderer 设备（含 AVTransport 控制地址）。
//

#import <Foundation/Foundation.h>

@interface DLNADevice : NSObject

@property (nonatomic, copy) NSString *friendlyName;           // 如 "客厅电视"
@property (nonatomic, copy) NSString *manufacturer;
@property (nonatomic, copy) NSString *modelName;
@property (nonatomic, copy) NSString *udn;                    // uuid:...
@property (nonatomic, copy) NSString *location;               // 设备描述 XML 的 URL
@property (nonatomic, copy) NSString *host;                   // 设备 IP / 主机名
@property (nonatomic, copy) NSString *avTransportControlURL;  // 绝对 URL
@property (nonatomic, copy) NSString *renderingControlURL;    // 绝对 URL，可能为 nil

- (NSString *)displayName; // friendlyName，空则 host

/// 解析设备描述 XML（UPnP device description）
+ (instancetype)deviceFromDescriptionData:(NSData *)data location:(NSString *)location;

- (NSDictionary *)dictionaryRepresentation;
+ (instancetype)deviceWithDictionary:(NSDictionary *)dict;

@end
