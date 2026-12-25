//
//  LibraryViewController.h
//  KaraokeCast
//
//  KTV 点歌台（曲库首页）：
//  - 顶部搜索（本地曲库 300ms 防抖 + 在线云曲库酷狗MV 远程搜索）
//  - 分类标签：全部 / 最近 / 常唱 / 歌手 / 拼音（A-Z 点歌）
//  - 两列大卡片网格：本地歌曲（原唱/伴唱/歌词徽标 + 投屏/补下载按钮）
//    与在线云曲库结果（下载 原唱+伴唱 视频，自动配对）
//  - 点本地歌曲 → 通过 DLNA 投屏到电视并进入歌词屏；长按 → 删除
//

#import <UIKit/UIKit.h>

@interface LibraryViewController : UIViewController

@end
