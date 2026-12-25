//
//  LyricsView.h
//  KaraokeCast
//
//  歌词屏绘制视图：当前行居中高亮，其余行按行高自动上下排列。
//  使用 drawRect: 直接绘制可见的若干行，不用 UITableView/ScrollView，1GB 内存老设备更省。
//

#import <UIKit/UIKit.h>
#import "LyricsParser.h"

@interface LyricsView : UIView

@property (nonatomic, assign) CGFloat horizontalInset; // 左右留白，默认 40

- (void)setLines:(NSArray<LyricLine *> *)lines;
- (void)setPlaceholderText:(NSString *)text;
/// 根据时间更新当前高亮行（时间不变时只会在行切换时重绘）
- (void)updateWithTime:(NSTimeInterval)time;

@end
