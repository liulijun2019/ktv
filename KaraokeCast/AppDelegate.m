//
//  AppDelegate.m
//  KaraokeCast
//

#import "AppDelegate.h"
#import "AppPaths.h"
#import "CacheManager.h"
#import "DatabaseManager.h"
#import "DownloadManager.h"
#import "LibraryScanner.h"
#import "MainTabBarController.h"
#import "CrashLogger.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    [CrashLogger install];
    [CrashLogger logStep:@"didFinishLaunching begin"];
    // 1. 沙盒目录（Documents/vocal、inst、lrc、covers、karaoke.db）
    [AppPaths prepareDirectories];

    // 2. 数据库建表 / FTS5
    if (![[DatabaseManager sharedManager] open]) {
        NSLog(@"[App] 数据库打开失败");
    }

    // 3. 恢复下载队列（后台 NSURLSession 重用 identifier，自动重新关联未完成任务）
    [DownloadManager sharedManager];

    // 4. UI
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[MainTabBarController alloc] init];
    [self.window makeKeyAndVisible];

    // 5. 启动即扫描 Documents/vocal 与 Documents/inst（后台线程，不阻塞启动）
    [[LibraryScanner sharedScanner] scanAsyncWithCompletion:nil];

    // 6. 缓存上限检查（LRU 淘汰在线歌曲）
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        [[CacheManager sharedManager] enforceLimit];
    });

    return YES;
}

- (void)application:(UIApplication *)application handleEventsForBackgroundURLSession:(NSString *)identifier completionHandler:(void (^)(void))completionHandler {
    if ([identifier isEqualToString:DownloadManagerBackgroundSessionIdentifier]) {
        // 系统在后台下载任务全部结束后回调，等 DownloadManager 的 delegate 事件处理完再调用
        [DownloadManager sharedManager].backgroundCompletionHandler = completionHandler;
    } else {
        completionHandler();
    }
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    // 队列状态已实时持久化到 queue.json，这里无需额外处理
}

- (void)applicationWillTerminate:(UIApplication *)application {
    // 后台会话中的下载任务由系统接管继续
}

@end
