//
//  KTVOnlineCardCell.h
//  KaraokeCast
//
//  KTV 点歌台 · 在线云曲库卡片（酷狗MV 视频结果）：
//  封面 + 歌名 + 歌手时长 + 「视频」标记 + 「下载 原唱+伴唱」按钮
//

#import <UIKit/UIKit.h>
#import "OnlineSong.h"

typedef NS_ENUM(NSInteger, KTVOnlineCardState) {
    KTVOnlineCardStateIdle = 0,      // 可下载
    KTVOnlineCardStateDownloading,   // 原唱/伴唱下载中
    KTVOnlineCardStateInLibrary,     // 曲库里原唱+伴唱都已存在
};

@interface KTVOnlineCardCell : UICollectionViewCell

+ (CGFloat)cardHeight;

@property (nonatomic, copy) void (^onDownloadTap)(void);

- (void)configureWithSong:(OnlineSong *)song state:(KTVOnlineCardState)state;

@end
