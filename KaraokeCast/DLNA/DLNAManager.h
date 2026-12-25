//
//  DLNAManager.h
//  KaraokeCast
//
//  DLNA 投屏调度（需求文档 4.4.1 整体流程）：
//  ① SSDP 组播发现电视 → ② 提取 AVTransport 控制 URL → ③ 启动内置 HTTP Server
//  ④ SetAVTransportURI(http://iPad IP:端口/xxx) → ⑤ Play → ⑥ 轮询 GetPositionInfo 驱动歌词同步
//

#import <Foundation/Foundation.h>
#import "Song.h"
#import "DLNADevice.h"
#import "HTTPServer.h"

extern NSString * const DLNAManagerStateDidChangeNotification;

typedef NS_ENUM(NSInteger, DLNAPlaybackState) {
    DLNAPlaybackStateIdle = 0,       // 未投屏
    DLNAPlaybackStateTransitioning,  // 设置地址/缓冲中
    DLNAPlaybackStatePlaying,        // 播放中
    DLNAPlaybackStatePaused,         // 已暂停
    DLNAPlaybackStateStopped,        // 已停止（含电视端播放结束）
    DLNAPlaybackStateError,          // 出错
};

@interface DLNAManager : NSObject

+ (instancetype)sharedManager;

@property (nonatomic, strong, readonly) DLNADevice *currentDevice;
@property (nonatomic, strong, readonly) HTTPServer *httpServer;
@property (nonatomic, strong, readonly) Song *currentSong;
@property (nonatomic, assign, readonly) SongFileKind currentKind;
@property (nonatomic, assign, readonly) DLNAPlaybackState playbackState;
@property (nonatomic, assign, readonly) NSTimeInterval position;    // 当前播放位置（秒，来自电视）
@property (nonatomic, assign, readonly) NSTimeInterval duration;    // 总时长（秒）
@property (nonatomic, assign, readonly) BOOL hasActiveMedia;        // 是否处于投屏会话中
@property (nonatomic, copy, readonly) NSString *lastErrorMessage;

/// 选择/清除投屏设备（会持久化，下次启动自动恢复）
- (void)selectDevice:(DLNADevice *)device;
- (void)clearDevice;

/// 搜索局域网内的 DLNA 渲染设备（completion 在主线程）
- (void)discoverDevicesWithCompletion:(void (^)(NSArray<DLNADevice *> *devices))completion;

/// 投屏一首歌（kind 选择原唱/伴奏）。内部会做 MD5 完整性校验，不匹配则标损坏并报错。
- (void)castSong:(Song *)song kind:(SongFileKind)kind completion:(void (^)(NSError *error))completion;

- (void)playWithCompletion:(void (^)(NSError *error))completion;
- (void)pauseWithCompletion:(void (^)(NSError *error))completion;
- (void)stopWithCompletion:(void (^)(NSError *error))completion;
- (void)seekToSeconds:(NSTimeInterval)seconds completion:(void (^)(NSError *error))completion;

/// 立即刷新一次进度（仅对当前歌词行的更新无帮助，poll 每秒自动执行）
- (void)refreshNow;

/// 秒 → "mm:ss"
+ (NSString *)formatTime:(NSTimeInterval)seconds;

@end
