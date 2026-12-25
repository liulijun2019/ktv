//
//  CoverLoader.h
//  KaraokeCast
//
//  封面异步加载 + NSCache 缓存 + 后台缩放（避免老设备大图占内存）。
//

#import <UIKit/UIKit.h>
#import "Song.h"

@interface CoverLoader : NSObject

+ (instancetype)sharedLoader;

/// 本地封面（已缓存时同步回调），无封面/加载失败回调 nil
- (void)loadCoverForSong:(Song *)song completion:(void (^)(UIImage *image))completion;

/// 在线封面（按 URL 缓存，自动下载缩放），失败回调 nil
- (void)loadRemoteImageWithURL:(NSString *)urlString completion:(void (^)(UIImage *image))completion;

@end
