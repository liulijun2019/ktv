//
//  APISource.m
//  KaraokeCast
//

#import "APISource.h"

NSString * const APISourceTypeKuwo = @"kuwo";
NSString * const APISourceTypeKugouMV = @"kugou_mv";
NSString * const APISourceTypeNetease = @"netease";

@implementation APISource

+ (NSArray<NSString *> *)supportedTypes {
    return @[APISourceTypeKugouMV, APISourceTypeKuwo, APISourceTypeNetease];
}

+ (NSString *)displayNameForType:(NSString *)type {
    if ([type isEqualToString:APISourceTypeKugouMV]) {
        return @"酷狗MV（视频）";
    }
    if ([type isEqualToString:APISourceTypeKuwo]) {
        return @"酷我音乐（音频）";
    }
    if ([type isEqualToString:APISourceTypeNetease]) {
        return @"网易云音乐（音频）";
    }
    return type ?: @"未知";
}

+ (BOOL)isVideoType:(NSString *)type {
    return [type isEqualToString:APISourceTypeKugouMV];
}

+ (NSString *)templateHelpText {
    return @"占位符：{keyword} 关键词(自动URL编码)  {count} 每页数量  {page} 页码(从1开始)  {offset} 偏移量=(page-1)*count  {id} 平台ID  {hash} 附加标识";
}

+ (instancetype)defaultSourceWithType:(NSString *)type {
    APISource *source = [[APISource alloc] init];
    source.sourceId = [[NSUUID UUID] UUIDString];
    source.enabled = YES;
    if ([type isEqualToString:APISourceTypeKugouMV]) {
        // 酷狗 MV 搜索 + MV 地址解析（实测可用，含 UGC KTV 伴奏视频）
        source.name = @"酷狗MV";
        source.type = APISourceTypeKugouMV;
        source.video = YES;
        source.searchURL = @"http://mvsearch.kugou.com/mv_search?keyword={keyword}&page={page}&pagesize={count}&userid=0&clientver=&platform=WebFilter&filter=10&iscorrection=1&privilege_filter=0";
        source.downloadURL = @"http://m.kugou.com/app/i/mv.php?cmd=100&hash={hash}";
        source.lyricURL = @"";
    } else if ([type isEqualToString:APISourceTypeKuwo]) {
        // 酷我搜索（返回单引号伪 JSON）+ anti.s 取 MP3 地址 + 移动端歌词接口
        source.name = @"酷我音乐";
        source.type = APISourceTypeKuwo;
        source.video = NO;
        source.searchURL = @"https://search.kuwo.cn/r.s?all={keyword}&ft=music&itemset=web_2013&client=kt&pn={offset}&rn={count}&rformat=json&encoding=utf8";
        source.downloadURL = @"http://antiserver.kuwo.cn/anti.s?type=convert_url3&rid=MUSIC_{id}&format=mp3&response=url";
        source.lyricURL = @"http://m.kuwo.cn/newh5/singles/songinfoandlrc?musicId={id}";
    } else if ([type isEqualToString:APISourceTypeNetease]) {
        // 网易云搜索 + 外链 302 重定向 + 歌词接口
        source.name = @"网易云音乐";
        source.type = APISourceTypeNetease;
        source.video = NO;
        source.searchURL = @"https://music.163.com/api/search/get/web?s={keyword}&type=1&offset={offset}&limit={count}";
        source.downloadURL = @"https://music.163.com/song/media/outer/url?id={id}.mp3";
        source.lyricURL = @"https://music.163.com/api/song/lyric?id={id}&lv=1&kv=1&tv=-1";
    } else {
        source.name = @"自定义源";
        source.type = type ?: @"";
        source.video = NO;
        source.searchURL = @"";
        source.downloadURL = @"";
        source.lyricURL = @"";
    }
    return source;
}

+ (NSArray<APISource *> *)defaultSources {
    return @[
             [self defaultSourceWithType:APISourceTypeKugouMV],
             [self defaultSourceWithType:APISourceTypeKuwo],
             [self defaultSourceWithType:APISourceTypeNetease],
             ];
}

+ (NSString *)expandTemplate:(NSString *)template placeholders:(NSDictionary<NSString *, NSString *> *)values {
    if (template.length == 0) {
        return @"";
    }
    NSMutableString *result = [template mutableCopy];
    for (NSString *key in values) {
        NSString *token = [NSString stringWithFormat:@"{%@}", key];
        NSString *value = values[key] ?: @"";
        [result replaceOccurrencesOfString:token withString:value options:0 range:NSMakeRange(0, result.length)];
    }
    return [result copy];
}

- (NSString *)typeDisplayName {
    return [APISource displayNameForType:self.type];
}

- (id)copyWithZone:(NSZone *)zone {
    APISource *copy = [[APISource alloc] init];
    copy.sourceId = self.sourceId;
    copy.name = self.name;
    copy.type = self.type;
    copy.searchURL = self.searchURL;
    copy.downloadURL = self.downloadURL;
    copy.lyricURL = self.lyricURL;
    copy.enabled = self.enabled;
    copy.video = self.video;
    return copy;
}

- (NSDictionary *)dictionaryRepresentation {
    return @{
             @"sourceId": self.sourceId ?: @"",
             @"name": self.name ?: @"",
             @"type": self.type ?: @"",
             @"searchURL": self.searchURL ?: @"",
             @"downloadURL": self.downloadURL ?: @"",
             @"lyricURL": self.lyricURL ?: @"",
             @"enabled": @(self.enabled),
             @"video": @(self.video),
             };
}

+ (instancetype)sourceWithDictionary:(NSDictionary *)dict {
    APISource *source = [[APISource alloc] init];
    if (![dict isKindOfClass:[NSDictionary class]]) {
        return source;
    }
    source.sourceId = [dict[@"sourceId"] description] ?: [[NSUUID UUID] UUIDString];
    source.name = [dict[@"name"] description] ?: @"";
    source.type = [dict[@"type"] description] ?: @"";
    source.searchURL = [dict[@"searchURL"] description] ?: @"";
    source.downloadURL = [dict[@"downloadURL"] description] ?: @"";
    source.lyricURL = [dict[@"lyricURL"] description] ?: @"";
    source.enabled = dict[@"enabled"] ? [dict[@"enabled"] boolValue] : YES;
    source.video = dict[@"video"] ? [dict[@"video"] boolValue] : [APISource isVideoType:source.type];
    return source;
}

@end
