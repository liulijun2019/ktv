//
//  SearchEngine.h
//  KaraokeCast
//
//  本地搜索（需求文档模块二）：中文关键词(FTS5)、拼音首字母(前缀)、数字/字母(LIKE)
//  三种方式同时匹配，结果合并去重。
//

#import <Foundation/Foundation.h>
#import "Song.h"

@interface SearchEngine : NSObject

+ (instancetype)sharedEngine;

/// 合并三种匹配方式的结果，按 FTS rank → 拼音匹配 → LIKE 匹配 顺序去重
- (NSArray<Song *> *)searchKeyword:(NSString *)keyword limit:(NSInteger)limit;

@end
