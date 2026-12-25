//
//  PinyinHelper.h
//  KaraokeCast
//
//  内置 Resources/pinyin_initials.txt（约 2 万汉字 → 拼音首字母），不引入第三方库。
//  文件格式：每行 "字 字母"，如 "周 z"。
//

#import <Foundation/Foundation.h>

@interface PinyinHelper : NSObject

/// 取字符串的拼音首字母缩写：如 "周杰伦" → "zjl"，"晴天 (Jay)" → "qtjay"
+ (NSString *)pinyinAbbreviationForString:(NSString *)string;

/// 单字拼音首字母，查不到返回 0
+ (char)initialForCharacter:(unichar)ch;

/// 清空已加载的映射表（仅测试用）
+ (void)resetCache;

@end
