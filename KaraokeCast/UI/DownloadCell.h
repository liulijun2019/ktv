//
//  DownloadCell.h
//  KaraokeCast
//
//  下载列表 Cell：标题/歌手/来源/类型 + 进度条 + 状态文字 + 暂停/继续按钮。
//

#import <UIKit/UIKit.h>
#import "DownloadItem.h"

@interface DownloadCell : UITableViewCell

@property (nonatomic, copy) void (^onActionTap)(void);

+ (CGFloat)cellHeight;

- (void)configureWithItem:(DownloadItem *)item;

@end
