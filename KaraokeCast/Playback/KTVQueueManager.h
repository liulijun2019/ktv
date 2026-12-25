//
//  KTVQueueManager.h
//  KaraokeCast
//
//  KTV 点歌队列引擎：
//  - 「点歌」把歌曲加入「已点」等待列表（不是直接播放）；队列为空时自动播第一首
//  - 按已点列表顺序一首一首播放：一首播完自动下一首；切歌手动切下一首
//  - 支持 本机播放 / 投屏电视 输出方式切换、原唱/伴奏切换、重唱、停止
//  - 在线云曲库「下载并点歌」：先下载原唱+伴唱视频，入库后自动就绪并播放
//

#import <Foundation/Foundation.h>
#import "Song.h"
#import "OnlineSong.h"

extern NSString * const KTVQueueDidChangeNotification;          // 队列/当前播放条目变化（增删、切歌、就绪、错误）
extern NSString * const KTVQueuePlaybackErrorNotification;      // object: NSError
extern NSString * const KTVShowPlayerNotification;              // 请求显示播放页（视频/歌词屏，全屏）
extern NSString * const KTVOpenDevicePickerNotification;        // 需要选择投屏设备
extern NSString * const KTVFullscreenDidChangeNotification;     // userInfo[@"fullscreen"] = @(BOOL)
extern NSString * const KTVSwitchTabNotification;               // userInfo[@"index"] = @(NSInteger)

typedef NS_ENUM(NSInteger, KTVOutputMode) {
    KTVOutputModeLocal = 0, // 本机播放（iPad）
    KTVOutputModeCast = 1,  // DLNA 投屏到电视
};

@interface KTVQueueItem : NSObject
@property (nonatomic, copy) NSString *qid;
@property (nonatomic, assign) NSInteger songId;       // 0 = 在线下载中（尚未入库）
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, assign) NSTimeInterval duration;
@property (nonatomic, copy) NSString *mediaExtension; // mp3 / mp4 / mkv ...
@property (nonatomic, assign) BOOL hasVocal;
@property (nonatomic, assign) BOOL hasInst;
@property (nonatomic, assign) BOOL hasLyrics;
@property (nonatomic, assign) BOOL ready;             // 在线点歌下载入库前为 NO
@property (nonatomic, assign) SongFileKind playingKind;
@end

@interface KTVQueueManager : NSObject

+ (instancetype)sharedManager;

@property (nonatomic, assign, readonly) KTVOutputMode outputMode;
@property (nonatomic, strong, readonly) KTVQueueItem *currentItem;       // 正在播放（nil 表示没有）
@property (nonatomic, strong, readonly) NSArray<KTVQueueItem *> *waitingItems; // 等待播放（按顺序）
@property (nonatomic, assign, readonly) NSUInteger queuedCount;          // 当前 + 等待
@property (nonatomic, strong, readonly) NSError *lastError;              // 最近一次播放/投屏错误
@property (nonatomic, copy, readonly) NSString *deviceName;              // 投屏设备名（本机模式为「本机」）

/// 点歌：加入已点列表（已有正在播放则排队；没有则自动开始播放）。队列满 50 首返回 NO
- (BOOL)addLocalSong:(Song *)song;

/// 在线云曲库「下载并点歌」：自动下载原唱+伴唱视频，入库后进入已点列表并自动播放
- (void)orderOnlineSong:(OnlineSong *)song completion:(void (^)(NSUInteger queued, NSString *message))completion;

/// 已点列表操作
- (void)pinItemWithId:(NSString *)qid;      // 置顶（下一首播放）
- (void)deleteItemWithId:(NSString *)qid;   // 删除（删除正在播放的会自动切下一首）
- (void)clearWaitingItems;                  // 清空等待列表（不影响正在播放）
- (void)playItemWithId:(NSString *)qid;     // 立即切到某一首等待中的歌

/// 播放控制
- (void)nextSong;                           // 切歌：停止当前并播放下一首
- (void)togglePlayPause;
- (void)stopCurrent;                        // 停止（不切歌）
- (void)replayCurrent;                      // 重唱：从头重新播放当前歌曲
- (void)toggleKindForCurrent;               // 原唱/伴奏切换（重新播放当前歌曲）
- (void)setOutputMode:(KTVOutputMode)mode completion:(void (^)(NSError *error))completion;

/// 供播放页（NowPlaying）同步状态用
- (Song *)songForCurrentItem;
- (void)syncCurrentKind:(SongFileKind)kind;
- (void)syncOutputMode:(KTVOutputMode)mode;

@end
