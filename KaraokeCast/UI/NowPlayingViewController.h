//
//  NowPlayingViewController.h
//  KaraokeCast
//
//  歌词屏 + 播放控制：大屏歌词按播放进度逐行高亮（投屏时来自电视返回，本机播放时来自 AVPlayer），
//  支持「本机播放 / 投屏电视」两种方式随时切换、原唱/伴奏切换、播放/暂停、停止、重唱、
//  切歌（停止并返回列表）、拖动进度。
//

#import <UIKit/UIKit.h>
#import "Song.h"

typedef NS_ENUM(NSInteger, NowPlayingMode) {
    NowPlayingModeLocal = 0, // 本机播放（iPad 扬声器/屏幕）
    NowPlayingModeCast = 1,  // DLNA 投屏到电视
};

@interface NowPlayingViewController : UIViewController

/// 从曲库进入时携带（可选）：用于在播放请求完成前先展示歌曲信息
@property (nonatomic, strong) Song *initialSong;

/// 进入时的播放方式（默认本机播放；点歌时由曲库指定）
@property (nonatomic, assign) NowPlayingMode initialMode;

/// 以投屏方式播放指定音轨（push 之后立即调用）
- (void)castKind:(SongFileKind)kind;

/// 以本机播放方式播放指定音轨（push 之后立即调用）
- (void)playLocallyKind:(SongFileKind)kind;

@end
