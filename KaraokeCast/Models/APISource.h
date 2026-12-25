//
//  APISource.h
//  KaraokeCast
//
//  在线音乐源配置（需求文档 4.3.1 可配置多源架构）。
//  在文档 APISource 结构基础上扩展了 type / lyricURL / video 字段，
//  以适配真实可用的解析器（酷狗MV视频、酷我音频、网易云音频）。
//
//  URL 模板占位符：
//    {keyword} 已 URL 编码的关键词     {count} 每页数量
//    {page}    页码（从 1 开始）        {offset} (page-1)*count
//    {id}      平台内 ID               {hash}  附加标识（酷狗 MV hash）
//

#import <Foundation/Foundation.h>

extern NSString * const APISourceTypeKuwo;     // @"kuwo"      酷我音频（含 KTV 版伴奏、歌词）
extern NSString * const APISourceTypeKugouMV;  // @"kugou_mv"  酷狗 MV 视频（含 UGC KTV 伴奏视频）
extern NSString * const APISourceTypeNetease;  // @"netease"   网易云音频（含伴奏、歌词）

@interface APISource : NSObject <NSCopying>

@property (nonatomic, copy) NSString *sourceId;    // 唯一 id
@property (nonatomic, copy) NSString *name;        // 源名称，如 "酷我音乐"
@property (nonatomic, copy) NSString *type;        // 解析器类型，见 APISourceType*
@property (nonatomic, copy) NSString *searchURL;   // 搜索接口模板
@property (nonatomic, copy) NSString *downloadURL; // 下载地址解析接口模板
@property (nonatomic, copy) NSString *lyricURL;    // 歌词接口模板（可空）
@property (nonatomic, assign) BOOL enabled;        // 是否启用
@property (nonatomic, assign) BOOL video;          // 该源是否返回视频

+ (instancetype)defaultSourceWithType:(NSString *)type;
+ (NSArray<APISource *> *)defaultSources;

+ (NSArray<NSString *> *)supportedTypes;
+ (NSString *)displayNameForType:(NSString *)type;
+ (BOOL)isVideoType:(NSString *)type;
+ (NSString *)templateHelpText;

/// 展开 URL 模板，values 的 key 不带花括号，如 @{@"keyword": @"晴天"}（需已编码）
+ (NSString *)expandTemplate:(NSString *)template placeholders:(NSDictionary<NSString *, NSString *> *)values;

- (NSString *)typeDisplayName;
- (NSDictionary *)dictionaryRepresentation;
+ (instancetype)sourceWithDictionary:(NSDictionary *)dict;

@end
