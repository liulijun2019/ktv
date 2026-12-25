//
//  MainTabBarController.m
//  KaraokeCast
//

#import "MainTabBarController.h"
#import "MiniPlayerView.h"
#import "KTVHomeViewController.h"
#import "LibraryViewController.h"
#import "OnlineSearchViewController.h"
#import "DownloadListViewController.h"
#import "SettingsViewController.h"
#import "NowPlayingViewController.h"
#import "CacheManager.h"
#import "NetworkUtils.h"
#import "DLNAManager.h"
#import "LocalPlaybackManager.h"

@interface MainTabBarController ()
@property (nonatomic, strong) MiniPlayerView *miniPlayer;
@property (nonatomic, assign) BOOL lowSpaceChecked;
@end

@implementation MainTabBarController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor whiteColor];

    KTVHomeViewController *home = [[KTVHomeViewController alloc] init];
    OnlineSearchViewController *online = [[OnlineSearchViewController alloc] init];
    DownloadListViewController *downloads = [[DownloadListViewController alloc] init];
    SettingsViewController *settings = [[SettingsViewController alloc] init];

    NSArray *controllers = @[home, online, downloads, settings];
    NSArray *titles = @[@"点歌台", @"在线", @"下载", @"设置"];
    NSMutableArray *navControllers = [NSMutableArray array];
    for (NSUInteger i = 0; i < controllers.count; i++) {
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:controllers[i]];
        nav.tabBarItem = [[UITabBarItem alloc] initWithTitle:titles[i] image:nil tag:(NSInteger)i];
        [navControllers addObject:nav];
    }
    self.viewControllers = navControllers;

    self.miniPlayer = [[MiniPlayerView alloc] initWithFrame:CGRectZero];
    __weak typeof(self) weakSelf = self;
    self.miniPlayer.onTap = ^{
        [weakSelf openNowPlaying];
    };
    [self.view addSubview:self.miniPlayer];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryDidChange:)
                                                 name:LibraryDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(cacheDidEvict:)
                                                 name:CacheManagerDidEvictNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat y = self.tabBar.frame.origin.y - kMiniPlayerHeight;
    self.miniPlayer.frame = CGRectMake(0, y, self.view.bounds.size.width, kMiniPlayerHeight);
    [self.view bringSubviewToFront:self.miniPlayer];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.lowSpaceChecked) {
        self.lowSpaceChecked = YES;
        if ([CacheManager isLowSpace]) {
            [self showAlertWithTitle:@"存储空间不足"
                             message:[NSString stringWithFormat:@"设备剩余空间不足 500MB（当前剩余 %@），可能影响下载与投屏，请及时清理。", [NetworkUtils formatBytes:[CacheManager freeSpaceBytes]]]];
        }
    }
}

- (void)openNowPlaying {
    UINavigationController *nav = (UINavigationController *)self.selectedViewController;
    if (![nav isKindOfClass:[UINavigationController class]]) {
        return;
    }
    if ([nav.topViewController isKindOfClass:[NowPlayingViewController class]]) {
        return;
    }
    LocalPlaybackManager *local = [LocalPlaybackManager sharedManager];
    DLNAManager *dlna = [DLNAManager sharedManager];
    BOOL localBusy = local.currentSong != nil && (local.state == LocalPlaybackStatePlaying || local.state == LocalPlaybackStateBuffering || local.state == LocalPlaybackStatePaused);
    BOOL dlnaBusy = dlna.currentSong != nil && (dlna.playbackState == DLNAPlaybackStatePlaying || dlna.playbackState == DLNAPlaybackStateTransitioning || dlna.playbackState == DLNAPlaybackStatePaused);
    if (!local.currentSong && !dlna.currentSong) {
        return;
    }
    BOOL useLocal = localBusy || (!dlnaBusy && local.currentSong != nil);
    NowPlayingViewController *nowPlaying = [[NowPlayingViewController alloc] init];
    nowPlaying.initialMode = useLocal ? NowPlayingModeLocal : NowPlayingModeCast;
    nowPlaying.initialSong = useLocal ? local.currentSong : dlna.currentSong;
    [nav pushViewController:nowPlaying animated:YES];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    if (self.presentedViewController) {
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Notifications

- (void)libraryDidChange:(NSNotification *)note {
    // 迷你条引用的当前歌曲可能在扫描/清理后失效，刷新一次封面与标题
    [self.miniPlayer refresh];
}

- (void)cacheDidEvict:(NSNotification *)note {
    NSInteger count = [note.object isKindOfClass:[NSNumber class]] ? [note.object integerValue] : 0;
    if (count > 0) {
        [self showAlertWithTitle:@"缓存已清理"
                         message:[NSString stringWithFormat:@"缓存超出上限，已按「最久未播放优先」自动删除 %ld 首在线歌曲。", (long)count]];
    }
}

@end
