//
//  SongNameUtil.h
//  KaraokeCast
//
//  歌名清洗、原唱/伴奏判断、文件名安全化、音视频配对用的基础名计算。
//

#import <Foundation/Foundation.h>

@interface SongNameUtil : NSObject

/// 解码在线接口常见的 HTML 实体：&nbsp; &amp; &quot; &#39; &lt; &gt; 及 &#NNN;
+ (NSString *)decodeHTMLEntities:(NSString *)string;

/// 标题是否带有"伴奏 / KTV / 消音 / 纯音乐"等伴奏特征
+ (BOOL)isAccompanimentTitle:(NSString *)title;

/// 去掉 "(KTV版伴奏)" "（伴奏）" "- 伴奏版" 等修饰，得到干净歌名，用于跨源配对
+ (NSString *)cleanTitle:(NSString *)title;

/// 去掉文件系统非法字符（/ \ : * ? " < > | 及控制字符），限制长度
+ (NSString *)sanitizeFileName:(NSString *)name;

/// 落地文件名（不含扩展名）：有歌手时为 "歌手 - 歌名"，否则 "歌名"
+ (NSString *)baseNameForTitle:(NSString *)title artist:(NSString *)artist;

/// 从 "歌手 - 歌名" 中拆出歌名；不含分隔符时返回原串
+ (NSString *)titleFromBaseName:(NSString *)baseName;

/// 从 "歌手 - 歌名" 中拆出歌手；不含分隔符时返回空串
+ (NSString *)artistFromBaseName:(NSString *)baseName;

/// 文件名（可带扩展名）→ 配对基础名：去掉扩展名与 "_vocal" / "_inst" 后缀
+ (NSString *)baseNameFromFileName:(NSString *)fileName;

@end
