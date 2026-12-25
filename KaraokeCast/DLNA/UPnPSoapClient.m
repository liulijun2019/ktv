//
//  UPnPSoapClient.m
//  KaraokeCast
//

#import "UPnPSoapClient.h"

NSString * const UPnPServiceAVTransport = @"urn:schemas-upnp-org:service:AVTransport:1";
NSString * const UPnPServiceRenderingControl = @"urn:schemas-upnp-org:service:RenderingControl:1";

static NSError *soapError(NSString *message) {
    return [NSError errorWithDomain:@"KaraokeCastUPnP" code:-1
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"投屏控制失败"}];
}

@interface UPnPSimpleXMLParser : NSObject <NSXMLParserDelegate>
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *values;
@property (nonatomic, strong) NSMutableArray<NSString *> *stack;
@property (nonatomic, strong) NSMutableString *text;
@end

@implementation UPnPSimpleXMLParser

- (instancetype)init {
    self = [super init];
    if (self) {
        _values = [NSMutableDictionary dictionary];
        _stack = [NSMutableArray array];
        _text = [NSMutableString string];
    }
    return self;
}

- (NSString *)localName:(NSString *)name {
    if (name.length == 0) {
        return @"";
    }
    NSRange colon = [name rangeOfString:@":"];
    if (colon.location != NSNotFound) {
        return [name substringFromIndex:colon.location + 1];
    }
    return name;
}

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)elementName namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName attributes:(NSDictionary *)attributeDict {
    [self.stack addObject:[self localName:elementName]];
    [self.text setString:@""];
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    if (string) {
        [self.text appendString:string];
    }
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)elementName namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName {
    NSString *name = [self localName:elementName];
    NSString *value = [self.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    // 仅记录叶子元素的文本（顶层 Response/Envelope 不算）
    if (self.stack.count > 1 && value.length > 0 && self.values[name] == nil) {
        self.values[name] = value;
    }
    if (self.stack.count > 0) {
        [self.stack removeLastObject];
    }
    [self.text setString:@""];
}

@end

@implementation UPnPSoapClient

+ (NSString *)escapeXML:(NSString *)string {
    if (string.length == 0) {
        return @"";
    }
    NSMutableString *s = [string mutableCopy];
    [s replaceOccurrencesOfString:@"&" withString:@"&amp;" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"<" withString:@"&lt;" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@">" withString:@"&gt;" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"\"" withString:@"&quot;" options:0 range:NSMakeRange(0, s.length)];
    [s replaceOccurrencesOfString:@"'" withString:@"&apos;" options:0 range:NSMakeRange(0, s.length)];
    return [s copy];
}

+ (NSDictionary<NSString *, NSString *> *)parseXMLResponseData:(NSData *)data {
    if (data.length == 0) {
        return @{};
    }
    UPnPSimpleXMLParser *delegate = [[UPnPSimpleXMLParser alloc] init];
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    parser.delegate = delegate;
    [parser parse];
    return [delegate.values copy];
}

+ (NSURLSessionDataTask *)callAction:(NSString *)action
                         serviceType:(NSString *)serviceType
                          controlURL:(NSString *)controlURL
                           arguments:(NSArray<NSArray<NSString *> *> *)arguments
                          completion:(UPnPSoapCompletion)completion {
    NSURL *url = [NSURL URLWithString:controlURL ?: @""];
    if (!url || action.length == 0 || serviceType.length == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                completion(nil, soapError(@"电视控制地址无效，请重新搜索设备"));
            }
        });
        return nil;
    }

    NSMutableString *argsXML = [NSMutableString string];
    for (NSArray<NSString *> *pair in arguments) {
        if (pair.count < 2) {
            continue;
        }
        NSString *name = pair[0];
        NSString *value = pair[1] ?: @"";
        [argsXML appendFormat:@"<%@>%@</%@>", name, [self escapeXML:value], name];
    }
    // 需求文档 4.4.4 SOAP 信封格式
    NSString *body = [NSString stringWithFormat:
                      @"<?xml version=\"1.0\" encoding=\"utf-8\"?>\r\n"
                      @"<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">"
                      @"<s:Body>"
                      @"<u:%@ xmlns:u=\"%@\">%@</u:%@>"
                      @"</s:Body>"
                      @"</s:Envelope>",
                      action, serviceType, argsXML, action];

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:8];
    request.HTTPMethod = @"POST";
    [request setValue:@"text/xml; charset=\"utf-8\"" forHTTPHeaderField:@"Content-Type"];
    [request setValue:[NSString stringWithFormat:@"\"%@#%@\"", serviceType, action] forHTTPHeaderField:@"SOAPAction"];
    [request setValue:@"Darwin/17.0 UPnP/1.0 KaraokeCast/1.0" forHTTPHeaderField:@"User-Agent"];
    request.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];

    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) {
            NSString *msg = error.code == NSURLErrorTimedOut
                ? @"电视响应超时，请检查电视是否开机且与 iPad 在同一 Wi-Fi"
                : [NSString stringWithFormat:@"无法连接电视：%@", error.localizedDescription];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) {
                    completion(nil, soapError(msg));
                }
            });
            return;
        }
        NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        NSDictionary<NSString *, NSString *> *values = data ? [self parseXMLResponseData:data] : @{};
        if (status == 200) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (completion) {
                    completion(values, nil);
                }
            });
            return;
        }
        NSString *fault = values[@"faultstring"] ?: values[@"errorDescription"] ?: @"";
        NSString *code = values[@"errorCode"] ?: @"";
        NSString *msg = fault.length > 0
            ? [NSString stringWithFormat:@"电视返回错误：%@（%@）", fault, code]
            : [NSString stringWithFormat:@"电视返回错误（HTTP %ld）", (long)status];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (completion) {
                completion(values, soapError(msg));
            }
        });
    }];
    [task resume];
    return task;
}

@end
