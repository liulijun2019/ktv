//
//  NowPlayingViewController.h
//  KaraokeCast
//
//  歌词屏 + 投屏控制：大屏歌词按电视返回的播放进度逐行高亮，
//  支持原唱/伴奏切换、播放/暂停、停止、重唱（从头）、切歌（停止并返回列表）、拖动进度。
//

#import <UIKit/UIKit.h>
#import "Song.h"

@interface NowPlayingViewController : UIViewController

/// 从曲库进入时携带（可选）：用于在投屏请求完成前先展示歌曲信息
@property (nonatomic, strong) Song *initialSong;

/// 以指定音轨开始投屏（push 之后立即调用）
- (void)castKind:(SongFileKind)kind;

@end
