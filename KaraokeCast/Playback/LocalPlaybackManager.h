//
//  LocalPlaybackManager.h
//  KaraokeCast
//
//  本机播放器（AVPlayer）：在 iPad 上直接播放本地原唱/伴奏文件（音频 mp3/m4a… 与 mp4/mov 视频），
//  与 DLNAManager（投屏到电视）并列，用户可在点歌时或歌词屏内选择「本机播放」或「投屏电视」。
//  注意：酷狗 MV 下载的 mkv 容器 AVPlayer 不支持，会明确报错并提示改用投屏。
//

#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import "Song.h"

extern NSString * const LocalPlaybackManagerStateDidChangeNotification;

typedef NS_ENUM(NSInteger, LocalPlaybackState) {
    LocalPlaybackStateIdle = 0,   // 尚未播放
    LocalPlaybackStateBuffering,  // 加载中
    LocalPlaybackStatePlaying,    // 播放中
    LocalPlaybackStatePaused,     // 已暂停
    LocalPlaybackStateStopped,    // 已停止（含播放结束）
    LocalPlaybackStateError,      // 出错
};

@interface LocalPlaybackManager : NSObject

+ (instancetype)sharedManager;

@property (nonatomic, strong, readonly) Song *currentSong;
@property (nonatomic, assign, readonly) SongFileKind currentKind;
@property (nonatomic, assign, readonly) LocalPlaybackState state;
@property (nonatomic, assign, readonly) NSTimeInterval position;   // 秒
@property (nonatomic, assign, readonly) NSTimeInterval duration;   // 秒
@property (nonatomic, assign, readonly) BOOL hasActiveMedia;       // 已有可控制的媒体会话
@property (nonatomic, assign, readonly) BOOL isVideo;              // 当前媒体是否视频
@property (nonatomic, copy, readonly) NSString *lastErrorMessage;
@property (nonatomic, strong, readonly) AVPlayer *player;

/// 播放指定歌曲的指定音轨（原唱/伴奏）。文件不存在或格式不支持时 completion 返回错误。
- (void)playSong:(Song *)song kind:(SongFileKind)kind completion:(void (^)(NSError *error))completion;

- (void)playWithCompletion:(void (^)(NSError *error))completion;
- (void)pauseWithCompletion:(void (^)(NSError *error))completion;
- (void)stopWithCompletion:(void (^)(NSError *error))completion;
- (void)seekToSeconds:(NSTimeInterval)seconds completion:(void (^)(NSError *error))completion;

/// 文件扩展名是否可用本机 AVPlayer 播放（mkv/avi/flv/wmv 等不支持）
+ (BOOL)isPlayableExtension:(NSString *)ext;

@end
