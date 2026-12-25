//
//  KTVSongCardCell.h
//  KaraokeCast
//
//  KTV 点歌台 · 本地曲库卡片（两列网格）：
//  封面 + 歌名 + 歌手时长 + 原唱/伴唱/歌词状态标签 + 操作按钮（投屏点歌 / 下载原唱视频 / 下载伴唱视频）
//

#import <UIKit/UIKit.h>
#import "Song.h"

@interface KTVSongCardCell : UICollectionViewCell

/// 卡片高度（固定值，UICollectionViewFlowLayout 用）
+ (CGFloat)cardHeight;

/// 底部按钮点击：投屏 / 下载原唱 / 下载伴唱
@property (nonatomic, copy) void (^onActionTap)(void);
/// 长按卡片：删除
@property (nonatomic, copy) void (^onDeleteRequest)(void);

- (void)configureWithSong:(Song *)song corrupt:(BOOL)corrupt;

@end
