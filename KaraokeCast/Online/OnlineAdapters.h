//
//  OnlineAdapters.h
//  KaraokeCast
//
//  各内置解析器的工厂函数（避免为每个适配器单独暴露头文件）。
//

#import <Foundation/Foundation.h>
#import "OnlineSourceAdapter.h"

id<OnlineSourceAdapter> KCKuwoAdapterCreate(void);
id<OnlineSourceAdapter> KCKugouMVAdapterCreate(void);
id<OnlineSourceAdapter> KCNeteaseAdapterCreate(void);
