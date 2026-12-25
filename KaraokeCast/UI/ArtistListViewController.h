//
//  ArtistListViewController.h
//  KaraokeCast
//
//  歌手二级列表：按歌手筛选曲库。
//

#import <UIKit/UIKit.h>

@interface ArtistListViewController : UITableViewController

/// 当前已选歌手（空串表示"全部"）
@property (nonatomic, copy) NSString *selectedArtist;
/// 选择回调；artist 为 nil 表示"全部歌手"
@property (nonatomic, copy) void (^onSelect)(NSString *artist);

@end
