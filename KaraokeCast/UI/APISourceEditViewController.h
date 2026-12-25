//
//  APISourceEditViewController.h
//  KaraokeCast
//
//  API 源编辑页：名称、解析类型、启用、搜索/下载/歌词 URL 模板。
//

#import <UIKit/UIKit.h>
#import "APISource.h"

@interface APISourceEditViewController : UITableViewController

/// source 为 nil 表示新增
- (instancetype)initWithSource:(APISource *)source;

@property (nonatomic, copy) void (^onSave)(APISource *source);

@end
