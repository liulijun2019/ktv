//
//  KTVControlBar.h
//  KaraokeCast
//
//  横屏底部 KTV 播放控制条（常驻在点歌台/曲库/在线/下载/设置页底部）：
//  封面+歌名+状态 ｜ 本机|投屏 ｜ 原唱/伴奏 ｜ 重唱 ｜ 暂停/播放 ｜ 切歌 ｜ 显示视频
//

#import <UIKit/UIKit.h>

extern const CGFloat kKTVControlBarHeight; // 74pt

@interface KTVControlBar : UIView

/// 用于弹出设备选择等，由根容器设置
@property (nonatomic, weak) UIViewController *host;

- (void)refresh;

@end
