//
//  MiniPlayerView.h
//  KaraokeCast
//
//  悬浮在 TabBar 上方的"正在播放"迷你条：显示当前歌曲 + 电视端状态 + 播放/暂停。
//

#import <UIKit/UIKit.h>

extern const CGFloat kMiniPlayerHeight; // 56pt，表格 VC 需预留底部间距

@interface MiniPlayerView : UIView

/// 点击迷你条（非按钮区域）回调，一般用于进入歌词屏
@property (nonatomic, copy) void (^onTap)(void);

- (void)refresh;

@end
