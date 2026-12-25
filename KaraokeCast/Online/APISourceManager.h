//
//  APISourceManager.h
//  KaraokeCast
//
//  API 源列表的持久化与顺序管理（设置页「API 源管理」使用）。
//

#import <Foundation/Foundation.h>
#import "APISource.h"

extern NSString * const APISourceManagerDidChangeNotification;

@interface APISourceManager : NSObject

+ (instancetype)sharedManager;

/// 全部源（按搜索尝试顺序）
- (NSArray<APISource *> *)sources;
/// 已启用且与视频/音频类型匹配的源（按顺序）
- (NSArray<APISource *> *)enabledSourcesForVideo:(BOOL)video;
- (APISource *)sourceWithId:(NSString *)sourceId;

/// 整体保存（增删改、拖拽排序后调用）
- (void)saveSources:(NSArray<APISource *> *)sources;
- (void)addSource:(APISource *)source;
- (void)removeSourceAtIndex:(NSInteger)index;
- (void)moveSourceFromIndex:(NSInteger)from toIndex:(NSInteger)to;
- (void)resetToDefaults;

@end
