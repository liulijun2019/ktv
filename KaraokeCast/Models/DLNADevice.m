//
//  DLNADevice.m
//  KaraokeCast
//

#import "DLNADevice.h"

@interface DLNADescriptionParser : NSObject <NSXMLParserDelegate>
@property (nonatomic, copy) NSString *friendlyName;
@property (nonatomic, copy) NSString *manufacturer;
@property (nonatomic, copy) NSString *modelName;
@property (nonatomic, copy) NSString *udn;
@property (nonatomic, copy) NSString *avTransportControlURL;
@property (nonatomic, copy) NSString *renderingControlURL;
@property (nonatomic, copy) NSString *location;

@property (nonatomic, copy) NSString *currentElement;
@property (nonatomic, strong) NSMutableString *currentText;
@property (nonatomic, strong) NSMutableDictionary *currentService;
@property (nonatomic, strong) NSMutableString *serviceText;
@end

@implementation DLNADescriptionParser

- (void)parser:(NSXMLParser *)parser didStartElement:(NSString *)elementName namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName attributes:(NSDictionary *)attributeDict {
    NSString *name = [self localName:elementName];
    self.currentElement = name;
    if ([name isEqualToString:@"service"]) {
        self.currentService = [NSMutableDictionary dictionary];
    } else if (self.currentService) {
        self.serviceText = [NSMutableString string];
    } else {
        self.currentText = [NSMutableString string];
    }
}

- (void)parser:(NSXMLParser *)parser foundCharacters:(NSString *)string {
    if (!string) {
        return;
    }
    if (self.currentService && self.serviceText) {
        [self.serviceText appendString:string];
    } else if (self.currentText) {
        [self.currentText appendString:string];
    }
}

- (void)parser:(NSXMLParser *)parser didEndElement:(NSString *)elementName namespaceURI:(NSString *)namespaceURI qualifiedName:(NSString *)qName {
    NSString *name = [self localName:elementName];
    if ([name isEqualToString:@"service"]) {
        NSString *serviceType = self.currentService[@"serviceType"] ?: @"";
        NSString *controlURL = [self.currentService[@"controlURL"] ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (controlURL.length > 0) {
            NSString *resolved = [self resolveControlURL:controlURL];
            if ([serviceType rangeOfString:@"AVTransport"].location != NSNotFound && self.avTransportControlURL.length == 0) {
                self.avTransportControlURL = resolved;
            } else if ([serviceType rangeOfString:@"RenderingControl"].location != NSNotFound && self.renderingControlURL.length == 0) {
                self.renderingControlURL = resolved;
            }
        }
        self.currentService = nil;
        self.serviceText = nil;
    } else if (self.currentService && self.serviceText) {
        NSString *text = [self.serviceText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (text.length > 0) {
            self.currentService[name] = text;
        }
        self.serviceText = nil;
    } else if (self.currentText) {
        NSString *text = [self.currentText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (text.length > 0) {
            if ([name isEqualToString:@"friendlyName"] && self.friendlyName.length == 0) {
                self.friendlyName = text;
            } else if ([name isEqualToString:@"manufacturer"] && self.manufacturer.length == 0) {
                self.manufacturer = text;
            } else if ([name isEqualToString:@"modelName"] && self.modelName.length == 0) {
                self.modelName = text;
            } else if ([name isEqualToString:@"UDN"] && self.udn.length == 0) {
                self.udn = text;
            }
        }
        self.currentText = nil;
    }
    self.currentElement = nil;
}

- (NSString *)localName:(NSString *)elementName {
    NSRange colon = [elementName rangeOfString:@":"];
    if (colon.location != NSNotFound) {
        return [elementName substringFromIndex:colon.location + 1];
    }
    return elementName ?: @"";
}

- (NSString *)resolveControlURL:(NSString *)controlURL {
    if ([controlURL hasPrefix:@"http://"] || [controlURL hasPrefix:@"https://"]) {
        return controlURL;
    }
    NSURL *base = [NSURL URLWithString:self.location];
    NSURL *resolved = [NSURL URLWithString:controlURL relativeToURL:base];
    return [[resolved absoluteURL] absoluteString];
}

@end

@implementation DLNADevice

- (NSString *)displayName {
    return self.friendlyName.length > 0 ? self.friendlyName : (self.host.length > 0 ? self.host : @"未知设备");
}

+ (instancetype)deviceFromDescriptionData:(NSData *)data location:(NSString *)location {
    if (data.length == 0) {
        return nil;
    }
    DLNADescriptionParser *delegate = [[DLNADescriptionParser alloc] init];
    delegate.location = location;
    NSXMLParser *parser = [[NSXMLParser alloc] initWithData:data];
    parser.delegate = delegate;
    if (![parser parse]) {
        // 即使解析中途出错，已提取到的信息仍可用
    }
    if (delegate.avTransportControlURL.length == 0) {
        return nil; // 不是可投屏的 MediaRenderer
    }
    DLNADevice *device = [[DLNADevice alloc] init];
    device.friendlyName = delegate.friendlyName ?: @"";
    device.manufacturer = delegate.manufacturer ?: @"";
    device.modelName = delegate.modelName ?: @"";
    device.udn = delegate.udn ?: @"";
    device.location = location ?: @"";
    device.host = [[NSURL URLWithString:location ?: @""] host] ?: @"";
    device.avTransportControlURL = delegate.avTransportControlURL;
    device.renderingControlURL = delegate.renderingControlURL;
    return device;
}

- (NSDictionary *)dictionaryRepresentation {
    return @{
             @"friendlyName": self.friendlyName ?: @"",
             @"manufacturer": self.manufacturer ?: @"",
             @"modelName": self.modelName ?: @"",
             @"udn": self.udn ?: @"",
             @"location": self.location ?: @"",
             @"host": self.host ?: @"",
             @"avTransportControlURL": self.avTransportControlURL ?: @"",
             @"renderingControlURL": self.renderingControlURL ?: @"",
             };
}

+ (instancetype)deviceWithDictionary:(NSDictionary *)dict {
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return nil;
    }
    DLNADevice *device = [[DLNADevice alloc] init];
    device.friendlyName = [dict[@"friendlyName"] description] ?: @"";
    device.manufacturer = [dict[@"manufacturer"] description] ?: @"";
    device.modelName = [dict[@"modelName"] description] ?: @"";
    device.udn = [dict[@"udn"] description] ?: @"";
    device.location = [dict[@"location"] description] ?: @"";
    device.host = [dict[@"host"] description] ?: @"";
    device.avTransportControlURL = [dict[@"avTransportControlURL"] description] ?: @"";
    device.renderingControlURL = [dict[@"renderingControlURL"] description] ?: @"";
    if (device.avTransportControlURL.length == 0) {
        return nil;
    }
    return device;
}

@end
