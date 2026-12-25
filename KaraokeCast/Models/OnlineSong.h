//
//  OnlineSong.h
//  KaraokeCast
//
//  在线搜索统一数据模型（需求文档 4.3.2）。
//

#import <Foundation/Foundation.h>

@class APISource;

@interface OnlineSong : NSObject

@property (nonatomic, copy) NSString *remoteId;    // 平台内 ID
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *album;
@property (nonatomic, assign) NSTimeInterval duration;
@property (nonatomic, copy) NSString *coverURL;
@property (nonatomic, copy) NSString *audioURL;    // 音频直链（可能为空，下载时再解析）
@property (nonatomic, copy) NSString *videoURL;    // 视频/MV 直链（可能为空，下载时再解析）
@property (nonatomic, copy) NSString *lyricURL;    // 歌词直链（可能为空）

// —— 扩展字段 ——
@property (nonatomic, copy) NSString *sourceId;    // 所属 API 源 id
@property (nonatomic, copy) NSString *sourceName;  // 所属源名称（展示用）
@property (nonatomic, copy) NSString *sourceType;  // kuwo / kugou_mv / netease
@property (nonatomic, assign) BOOL isVideo;        // 该结果是否为视频
@property (nonatomic, copy) NSString *extraHash;   // 下载地址解析所需附加标识（如酷狗 MV hash）

/// 唯一键：sourceId:remoteId
- (NSString *)uniqueKey;
/// 标题是否带伴奏特征（按伴奏下载到 inst/，否则到 vocal/）
- (BOOL)isAccompaniment;
/// 清洗后的歌名（去掉 "(KTV版伴奏)" 等）
- (NSString *)cleanTitle;
/// 落地文件名（不含扩展名）
- (NSString *)baseName;

- (NSDictionary *)dictionaryRepresentation;
+ (instancetype)songWithDictionary:(NSDictionary *)dict;

@end
