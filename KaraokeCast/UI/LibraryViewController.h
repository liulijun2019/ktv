//
//  LibraryViewController.h
//  KaraokeCast
//
//  KTV 点歌台 · 曲库列表页：
//  - 顶部搜索（本地曲库 300ms 防抖 + 在线云曲库酷狗MV 远程搜索）
//  - 分类标签：全部 / 最近 / 常唱 / 歌手 / 拼音（A-Z 点歌）
//  - 两列大卡片网格：本地歌曲与在线云曲库结果（下载 原唱+伴唱 视频，自动配对）
//  - 点本地歌曲 → 弹出选择「本机播放」或「投屏到电视」→ 进入歌词屏；长按 → 删除
//

#import <UIKit/UIKit.h>

@interface LibraryViewController : UIViewController

/// 预设分类：0 全部（默认）/ 1 最近（已点）/ 2 常唱（排行）/ 3 拼音（展开 A-Z 字母条）
@property (nonatomic, assign) NSInteger initialPreset;
/// 进入时预选歌手（首页「歌星」磁贴）
@property (nonatomic, copy) NSString *initialArtist;
/// 进入时预填搜索关键词并自动搜索（首页「新歌」「高清MV」磁贴）
@property (nonatomic, copy) NSString *initialKeyword;
/// 进入时自动聚焦搜索框（首页「歌名」「云端」「搜歌」）
@property (nonatomic, assign) BOOL focusSearchOnAppear;

@end
