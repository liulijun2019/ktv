//
//  CoverLoader.m
//  KaraokeCast
//

#import "CoverLoader.h"
#import "AppPaths.h"
#include <math.h>

static const CGFloat kThumbSide = 240.0; // 2x 下 120pt 缩略图

@interface CoverLoader ()
@property (nonatomic, strong) NSCache *cache;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSMutableArray *> *pending;
@property (nonatomic, strong) dispatch_queue_t decodeQueue;
@end

@implementation CoverLoader

+ (instancetype)sharedLoader {
    static CoverLoader *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[CoverLoader alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _cache = [[NSCache alloc] init];
        _cache.countLimit = 80;
        _pending = [NSMutableDictionary dictionary];
        _decodeQueue = dispatch_queue_create("com.karaoke.cover.decode", DISPATCH_QUEUE_CONCURRENT);
    }
    return self;
}

- (void)callCompletion:(void (^)(UIImage *))completion image:(UIImage *)image {
    if (!completion) {
        return;
    }
    if ([NSThread isMainThread]) {
        completion(image);
    } else {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(image);
        });
    }
}

- (UIImage *)downscaledSquareImageFromImage:(UIImage *)image side:(CGFloat)side {
    if (!image || image.size.width <= 0 || image.size.height <= 0) {
        return nil;
    }
    CGSize target = CGSizeMake(side, side);
    UIGraphicsBeginImageContextWithOptions(target, YES, 1.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) {
        UIGraphicsEndImageContext();
        return image;
    }
    // 背景
    [[UIColor colorWithWhite:0.15 alpha:1.0] setFill];
    CGContextFillRect(ctx, CGRectMake(0, 0, side, side));
    // aspect-fill
    CGFloat scale = MAX(side / image.size.width, side / image.size.height);
    CGFloat drawW = image.size.width * scale;
    CGFloat drawH = image.size.height * scale;
    [image drawInRect:CGRectMake((side - drawW) / 2.0, (side - drawH) / 2.0, drawW, drawH)];
    UIImage *result = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return result ?: image;
}

#pragma mark - Local covers

- (void)loadCoverForSong:(Song *)song completion:(void (^)(UIImage *))completion {
    NSString *path = [song absoluteCoverPath];
    if (path.length == 0) {
        [self callCompletion:completion image:nil];
        return;
    }
    UIImage *cached = [self.cache objectForKey:path];
    if (cached) {
        [self callCompletion:completion image:cached];
        return;
    }
    dispatch_async(self.decodeQueue, ^{
        UIImage *full = [UIImage imageWithContentsOfFile:path];
        UIImage *thumb = [self downscaledSquareImageFromImage:full side:kThumbSide];
        if (thumb) {
            [self.cache setObject:thumb forKey:path];
        }
        [self callCompletion:completion image:thumb];
    });
}

#pragma mark - Remote covers

- (void)loadRemoteImageWithURL:(NSString *)urlString completion:(void (^)(UIImage *))completion {
    if (urlString.length == 0) {
        [self callCompletion:completion image:nil];
        return;
    }
    UIImage *cached = [self.cache objectForKey:urlString];
    if (cached) {
        [self callCompletion:completion image:cached];
        return;
    }
    @synchronized (self.pending) {
        NSMutableArray *waiters = self.pending[urlString];
        if (waiters) {
            // 已有相同 URL 的请求在途，挂起等待
            if (completion) {
                [waiters addObject:[completion copy]];
            }
            return;
        }
        waiters = [NSMutableArray array];
        if (completion) {
            [waiters addObject:[completion copy]];
        }
        self.pending[urlString] = waiters;
    }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        [self finishRemoteURL:urlString image:nil];
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReturnCacheDataElseLoad timeoutInterval:10];
    [request setValue:@"Mozilla/5.0 (iPad; CPU OS 12_5_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/12.1 Mobile/15E148 Safari/604.1" forHTTPHeaderField:@"User-Agent"];
    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error || data.length < 16 || data.length > 5 * 1024 * 1024) {
            [self finishRemoteURL:urlString image:nil];
            return;
        }
        dispatch_async(self.decodeQueue, ^{
            UIImage *full = [UIImage imageWithData:data];
            UIImage *thumb = [self downscaledSquareImageFromImage:full side:kThumbSide];
            [self finishRemoteURL:urlString image:thumb];
        });
    }];
    [task resume];
}

- (void)finishRemoteURL:(NSString *)urlString image:(UIImage *)image {
    NSArray *waiters = nil;
    @synchronized (self.pending) {
        waiters = [self.pending[urlString] copy];
        [self.pending removeObjectForKey:urlString];
    }
    if (image) {
        [self.cache setObject:image forKey:urlString];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        for (id obj in waiters) {
            void (^block)(UIImage *) = obj;
            block(image);
        }
    });
}

@end
