//
//  OnlineSongCell.h
//  KaraokeCast
//
//  在线搜索结果 Cell：封面 + 歌名 + 歌手/专辑/时长 + 视频/音频·伴奏/原唱标签 + 下载按钮。
//

#import <UIKit/UIKit.h>
#import "OnlineSong.h"
#import "DownloadItem.h"

@interface OnlineSongCell : UITableViewCell

@property (nonatomic, copy) void (^onDownloadTap)(void);

+ (CGFloat)cellHeight;

/// item 为该歌曲在下载队列中的条目（可为 nil）；alreadyInLibrary 表示本地曲库已有对应音轨
- (void)configureWithSong:(OnlineSong *)song downloadItem:(DownloadItem *)item alreadyInLibrary:(BOOL)alreadyInLibrary;

@end
