//
//  MainTabBarController.m
//  KaraokeCast
//

#import "MainTabBarController.h"
#import "KTVHomeViewController.h"
#import "KTVQueueViewController.h"
#import "KTVControlBar.h"
#import "LibraryViewController.h"
#import "OnlineSearchViewController.h"
#import "DownloadListViewController.h"
#import "SettingsViewController.h"
#import "NowPlayingViewController.h"
#import "CastDeviceViewController.h"
#import "KTVQueueManager.h"
#import "DLNAManager.h"
#import "LocalPlaybackManager.h"
#import "CrashLogger.h"

static const CGFloat kSidebarWidth = 78.0;

@interface MainTabBarController () <UINavigationControllerDelegate>
@property (nonatomic, strong) UIView *sidebar;
@property (nonatomic, strong) NSArray<UIButton *> *sideButtons;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) NSArray<UINavigationController *> *navs;
@property (nonatomic, strong) KTVControlBar *controlBar;
@property (nonatomic, assign) NSInteger activeIndex;
@property (nonatomic, assign) BOOL sidebarHidden;
@property (nonatomic, assign) BOOL fullscreen;
@end

@implementation MainTabBarController

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.035 green:0.05 blue:0.10 alpha:1.0];

    [self buildSidebar];
    [self buildNavs];
    [self buildControlBar];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(queueChanged:) name:KTVQueueDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(showPlayerRequested:) name:KTVShowPlayerNotification object:nil];
    [nc addObserver:self selector:@selector(openDevicePickerRequested:) name:KTVOpenDevicePickerNotification object:nil];
    [nc addObserver:self selector:@selector(playbackErrorOccurred:) name:KTVQueuePlaybackErrorNotification object:nil];
    [nc addObserver:self selector:@selector(fullscreenChanged:) name:KTVFullscreenDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(switchTabRequested:) name:KTVSwitchTabNotification object:nil];

    [self switchToIndex:0];
    [self updateBadge];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Build UI

- (void)buildSidebar {
    self.sidebar = [[UIView alloc] initWithFrame:CGRectZero];
    self.sidebar.backgroundColor = [UIColor colorWithRed:0.045 green:0.065 blue:0.13 alpha:1.0];
    [self.view addSubview:self.sidebar];

    UIView *line = [[UIView alloc] initWithFrame:CGRectZero];
    line.tag = 501;
    line.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    [self.sidebar addSubview:line];

    NSArray<NSString *> *symbols = @[@"♪", @"≡", @"🔍", @"↓", @"⚙"];
    NSArray<NSString *> *titles = @[@"点歌台", @"已点", @"在线", @"下载", @"设置"];
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    for (NSUInteger i = 0; i < titles.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        NSString *title = [NSString stringWithFormat:@"%@\n%@", symbols[i], titles[i]];
        [button setTitle:title forState:UIControlStateNormal];
        button.titleLabel.numberOfLines = 2;
        button.titleLabel.textAlignment = NSTextAlignmentCenter;
        button.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
        button.titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
        button.tag = (NSInteger)i;
        [button addTarget:self action:@selector(sideTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.sidebar addSubview:button];
        [buttons addObject:button];
    }
    self.sideButtons = buttons;

    self.badgeLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.badgeLabel.font = [UIFont boldSystemFontOfSize:10.5];
    self.badgeLabel.textColor = [UIColor whiteColor];
    self.badgeLabel.backgroundColor = [UIColor colorWithRed:1.0 green:0.36 blue:0.42 alpha:1.0];
    self.badgeLabel.textAlignment = NSTextAlignmentCenter;
    self.badgeLabel.layer.cornerRadius = 9.0;
    self.badgeLabel.clipsToBounds = YES;
    self.badgeLabel.hidden = YES;
    [self.sidebar addSubview:self.badgeLabel];
}

- (void)buildNavs {
    KTVHomeViewController *home = [[KTVHomeViewController alloc] init];
    UINavigationController *homeNav = [[UINavigationController alloc] initWithRootViewController:home];
    homeNav.delegate = self;

    KTVQueueViewController *queue = [[KTVQueueViewController alloc] init];
    UINavigationController *queueNav = [[UINavigationController alloc] initWithRootViewController:queue];
    queueNav.navigationBarHidden = YES;

    OnlineSearchViewController *online = [[OnlineSearchViewController alloc] init];
    UINavigationController *onlineNav = [[UINavigationController alloc] initWithRootViewController:online];

    DownloadListViewController *downloads = [[DownloadListViewController alloc] init];
    UINavigationController *downloadsNav = [[UINavigationController alloc] initWithRootViewController:downloads];

    SettingsViewController *settings = [[SettingsViewController alloc] init];
    UINavigationController *settingsNav = [[UINavigationController alloc] initWithRootViewController:settings];

    self.navs = @[homeNav, queueNav, onlineNav, downloadsNav, settingsNav];

    UIColor *navDark = [UIColor colorWithRed:0.055 green:0.08 blue:0.16 alpha:1.0];
    for (UINavigationController *nav in self.navs) {
        nav.navigationBar.barStyle = UIBarStyleBlack;
        nav.navigationBar.translucent = NO;
        nav.navigationBar.barTintColor = navDark;
        nav.navigationBar.tintColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0];
        nav.navigationBar.titleTextAttributes = @{NSForegroundColorAttributeName: [UIColor colorWithWhite:0.95 alpha:1.0]};
        [self addChildViewController:nav];
        nav.view.frame = self.view.bounds;
        nav.view.hidden = YES;
        [self.view addSubview:nav.view];
        [nav didMoveToParentViewController:self];
    }
}

- (void)buildControlBar {
    self.controlBar = [[KTVControlBar alloc] initWithFrame:CGRectZero];
    self.controlBar.host = self;
    [self.view addSubview:self.controlBar];
}

#pragma mark - Layout

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    CGFloat sideW = self.sidebarHidden ? 0.0 : kSidebarWidth;
    self.sidebar.hidden = self.sidebarHidden;
    self.sidebar.frame = CGRectMake(0.0, 0.0, sideW, h);
    UIView *line = [self.sidebar viewWithTag:501];
    line.frame = CGRectMake(kSidebarWidth - 1.0, 0.0, 1.0, h);

    CGFloat top = MAX(self.view.safeAreaInsets.top, 20.0) + 10.0;
    CGFloat buttonH = 84.0;
    for (NSUInteger i = 0; i < self.sideButtons.count; i++) {
        UIButton *button = self.sideButtons[i];
        button.frame = CGRectMake(0.0, top + (CGFloat)i * (buttonH + 4.0), kSidebarWidth, buttonH);
    }
    if (!self.badgeLabel.hidden) {
        [self layoutBadge];
    }

    CGRect contentFrame = CGRectMake(sideW, 0.0, w - sideW, h);
    for (UINavigationController *nav in self.navs) {
        nav.view.frame = contentFrame;
    }
    self.controlBar.frame = CGRectMake(sideW, h - kKTVControlBarHeight, w - sideW, kKTVControlBarHeight);
}

- (void)layoutBadge {
    UIButton *queueButton = self.sideButtons.count > 1 ? self.sideButtons[1] : nil;
    if (!queueButton) {
        return;
    }
    CGFloat bw = MAX(22.0, 10.0 + self.badgeLabel.text.length * 8.0);
    self.badgeLabel.frame = CGRectMake(CGRectGetMidX(queueButton.frame) + 6.0, queueButton.frame.origin.y + 8.0, bw, 18.0);
}

#pragma mark - Navigation

- (void)switchToIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)self.navs.count) {
        return;
    }
    self.activeIndex = index;
    for (NSUInteger i = 0; i < self.navs.count; i++) {
        self.navs[i].view.hidden = ((NSInteger)i != index);
    }
    [self updateSidebarStyles];
    [self updateChrome];
    [self.view setNeedsLayout];
}

- (void)updateSidebarStyles {
    for (NSUInteger i = 0; i < self.sideButtons.count; i++) {
        UIButton *button = self.sideButtons[i];
        BOOL on = ((NSInteger)i == self.activeIndex);
        UIColor *color = on ? [UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0]
                            : [UIColor colorWithRed:0.49 green:0.53 blue:0.65 alpha:1.0];
        [button setTitleColor:color forState:UIControlStateNormal];
        button.backgroundColor = on ? [UIColor colorWithWhite:1.0 alpha:0.07] : [UIColor clearColor];
    }
}

- (void)updateChrome {
    BOOL onQueue = (self.activeIndex == 1);
    BOOL onNowPlaying = NO;
    if (self.activeIndex == 0) {
        onNowPlaying = [self.navs[0].topViewController isKindOfClass:[NowPlayingViewController class]];
    }
    self.controlBar.hidden = (onQueue || onNowPlaying || self.fullscreen);
    if (!self.controlBar.hidden) {
        [self.controlBar refresh];
    }
}

- (void)navigationController:(UINavigationController *)navigationController didShowViewController:(UIViewController *)viewController animated:(BOOL)animated {
    [self updateChrome];
    [self.view setNeedsLayout];
}

- (void)sideTapped:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index == self.activeIndex) {
        // 再点当前 Tab：回到该 Tab 根页面
        [self.navs[(NSUInteger)index] popToRootViewControllerAnimated:YES];
        return;
    }
    [self switchToIndex:index];
}

#pragma mark - Badge / notifications

- (void)queueChanged:(NSNotification *)note {
    [self updateBadge];
    [self updateChrome];
}

- (void)updateBadge {
    NSUInteger count = [KTVQueueManager sharedManager].queuedCount;
    if (count == 0) {
        self.badgeLabel.hidden = YES;
        return;
    }
    self.badgeLabel.hidden = NO;
    self.badgeLabel.text = (count > 99) ? @"99+" : [NSString stringWithFormat:@"%lu", (unsigned long)count];
    [self layoutBadge];
}

- (void)showPlayerRequested:(NSNotification *)note {
    [CrashLogger logStep:@"showPlayerRequested start"];
    [self switchToIndex:0];
    [CrashLogger logStep:@"showPlayerRequested switched to home tab"];
    if ([self.navs[0].topViewController isKindOfClass:[NowPlayingViewController class]]) {
        return;
    }
    UIViewController *top = self.navs[0].topViewController;
    if ([top isKindOfClass:[LibraryViewController class]]) {
        // 从曲库直接进入时 popToRoot 后返回点歌台
    }
    KTVQueueManager *queue = [KTVQueueManager sharedManager];
    NowPlayingViewController *np = [[NowPlayingViewController alloc] init];
    np.initialMode = (queue.outputMode == KTVOutputModeCast) ? NowPlayingModeCast : NowPlayingModeLocal;
    np.initialSong = [queue songForCurrentItem];
    [CrashLogger logStep:@"showPlayerRequested pushing NowPlaying"];
    [self.navs[0] pushViewController:np animated:YES];
    [CrashLogger logStep:@"showPlayerRequested push returned"];
}

- (void)openDevicePickerRequested:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self presentDevicePicker];
    });
}

- (void)presentDevicePicker {
    if (self.presentedViewController) {
        return;
    }
    CastDeviceViewController *picker = [[CastDeviceViewController alloc] init];
    picker.showsCancelButton = YES;
    __weak typeof(self) weakSelf = self;
    picker.onSelect = ^(DLNADevice *device) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        [[DLNAManager sharedManager] selectDevice:device];
        [strongSelf dismissViewControllerAnimated:YES completion:^{
            [[KTVQueueManager sharedManager] setOutputMode:KTVOutputModeCast completion:nil];
        }];
    };
    picker.onCancel = ^{
        [weakSelf dismissViewControllerAnimated:YES completion:nil];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

- (void)playbackErrorOccurred:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.presentedViewController) {
            return;
        }
        NSError *error = [note.object isKindOfClass:[NSError class]] ? note.object : nil;
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"播放失败"
                                                                       message:error.localizedDescription ?: @"未知错误"
                                                                preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
        [alert addAction:[UIAlertAction actionWithTitle:@"改用投屏电视" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [[KTVQueueManager sharedManager] setOutputMode:KTVOutputModeCast completion:nil];
        }]];
        [alert addAction:[UIAlertAction actionWithTitle:@"切歌播下一首" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [[KTVQueueManager sharedManager] nextSong];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
    });
}

- (void)fullscreenChanged:(NSNotification *)note {
    BOOL fs = [note.userInfo[@"fullscreen"] boolValue];
    self.fullscreen = fs;
    self.sidebarHidden = fs;
    [self.view setNeedsLayout];
    [self updateChrome];
}

- (void)switchTabRequested:(NSNotification *)note {
    NSInteger index = [note.userInfo[@"index"] integerValue];
    [self switchToIndex:index];
}

@end
