//
//  OnlineSearchService.h
//  KaraokeCast
//
//  在线搜索调度：按顺序尝试已启用的源（视频/音频分别过滤），第一个成功的源返回结果；
//  全部失败时提示「网络源不可用，请检查设置或改用本地导入」。
//

#import <Foundation/Foundation.h>
#import "OnlineSong.h"
#import "APISource.h"
#import "OnlineSourceAdapter.h"

typedef void (^OnlineSearchCompletion)(NSArray<OnlineSong *> *songs, APISource *usedSource, NSError *error);

@interface OnlineSearchService : NSObject

+ (instancetype)sharedService;

/// type → 适配器；未知类型返回 nil
+ (id<OnlineSourceAdapter>)adapterForType:(NSString *)type;

/// 搜索（completion 在主线程回调）。videoOnly=YES 仅尝试视频源，NO 仅尝试音频源。
- (void)searchKeyword:(NSString *)keyword
             videoOnly:(BOOL)videoOnly
                 count:(NSInteger)count
            completion:(OnlineSearchCompletion)completion;

- (void)cancelCurrentSearch;

@end
