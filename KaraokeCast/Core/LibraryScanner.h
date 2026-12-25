//
//  LibraryScanner.h
//  KaraokeCast
//
//  文件扫描导入（需求文档 4.1.3）：
//  - 扫描 Documents/vocal 与 Documents/inst
//  - 按文件名自动配对：晴天.mp4(inst/) + 晴天.mp4(vocal/)，或 晴天_vocal.mp4 + 晴天_inst.mp4
//  - 新文件写入 SQLite 并同步 FTS；已存在文件按 MD5 跳过；重复文件不重复入库
//  - 文件被移除时同步清理/删除记录
//

#import <Foundation/Foundation.h>
#import "Song.h"

@interface LibraryScanner : NSObject

+ (instancetype)sharedScanner;

/// 后台扫描，完成后回主线程回调并发出 LibraryDidChangeNotification
- (void)scanAsyncWithCompletion:(void (^)(NSInteger importedCount, NSInteger updatedCount))completion;

/// 删除歌曲记录及本地文件（原唱/伴奏/歌词/封面）
- (BOOL)deleteSong:(Song *)song;

@end
