//
//  UPnPSoapClient.h
//  KaraokeCast
//
//  UPnP AVTransport SOAP 控制客户端（需求文档 4.4.4）：
//  SetAVTransportURI / Play / Pause / Stop / Seek / GetPositionInfo / GetTransportInfo
//

#import <Foundation/Foundation.h>

extern NSString * const UPnPServiceAVTransport;       // urn:schemas-upnp-org:service:AVTransport:1
extern NSString * const UPnPServiceRenderingControl;  // urn:schemas-upnp-org:service:RenderingControl:1

typedef void (^UPnPSoapCompletion)(NSDictionary<NSString *, NSString *> *response, NSError *error);

@interface UPnPSoapClient : NSObject

/// 发送 SOAP 动作；completion 在主线程回调，response 为响应 XML 中叶子元素的 {元素名: 文本}
+ (NSURLSessionDataTask *)callAction:(NSString *)action
                         serviceType:(NSString *)serviceType
                          controlURL:(NSString *)controlURL
                           arguments:(NSArray<NSArray<NSString *> *> *)arguments
                          completion:(UPnPSoapCompletion)completion;

+ (NSString *)escapeXML:(NSString *)string;
+ (NSDictionary<NSString *, NSString *> *)parseXMLResponseData:(NSData *)data;

@end
