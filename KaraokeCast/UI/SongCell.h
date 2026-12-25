//
//  SongCell.h
//  KaraokeCast
//
//  曲库列表 Cell：封面缩略图 + 歌名 + 歌手 + 时长 + 资源标签（原唱/伴奏/歌词）。
//

#import <UIKit/UIKit.h>
#import "Song.h"

@interface SongCell : UITableViewCell

+ (CGFloat)cellHeight;

- (void)configureWithSong:(Song *)song;

@end
