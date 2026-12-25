//
//  NowPlayingViewController.m
//  KaraokeCast
//

#import "NowPlayingViewController.h"
#import "LyricsParser.h"
#import "LyricsView.h"
#import "CastDeviceViewController.h"
#import "DLNAManager.h"
#import "NetworkUtils.h"
#include <math.h>

static const CGFloat kTopBarHeight = 56.0;
static const CGFloat kBottomPanelHeight = 146.0;

@interface NowPlayingViewController ()
@property (nonatomic, strong) CAGradientLayer *gradientLayer;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIButton *backButton;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UISegmentedControl *kindControl;
@property (nonatomic, strong) LyricsView *lyricsView;
@property (nonatomic, strong) UIView *bottomPanel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *timeLeftLabel;
@property (nonatomic, strong) UISlider *progressSlider;
@property (nonatomic, strong) UILabel *timeRightLabel;
@property (nonatomic, strong) UIButton *replayButton;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *stopButton;
@property (nonatomic, strong) UIButton *nextButton;

@property (nonatomic, assign) NSInteger loadedSongId;   // 已加载歌词的歌曲
@property (nonatomic, assign) SongFileKind currentKind;
@property (nonatomic, assign) BOOL casting;             // 投屏请求进行中
@property (nonatomic, assign) BOOL isSeeking;           // 用户正在拖动进度条
@end

@implementation NowPlayingViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        _loadedSongId = 0;
        _currentKind = SongFileKindVocal;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.06 green:0.07 blue:0.13 alpha:1.0];

    // 背景渐变
    self.gradientLayer = [CAGradientLayer layer];
    self.gradientLayer.colors = @[(id)[UIColor colorWithRed:0.05 green:0.06 blue:0.13 alpha:1.0].CGColor,
                                  (id)[UIColor colorWithRed:0.12 green:0.07 blue:0.22 alpha:1.0].CGColor,
                                  (id)[UIColor colorWithRed:0.04 green:0.05 blue:0.10 alpha:1.0].CGColor];
    self.gradientLayer.startPoint = CGPointMake(0.0, 0.0);
    self.gradientLayer.endPoint = CGPointMake(1.0, 1.0);
    [self.view.layer insertSublayer:self.gradientLayer atIndex:0];

    [self buildTopBar];
    [self buildLyricsView];
    [self buildBottomPanel];
    [self refreshFromManager];
}

- (void)buildTopBar {
    self.topBar = [[UIView alloc] initWithFrame:CGRectZero];
    [self.view addSubview:self.topBar];

    self.backButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.backButton setTitle:@"‹ 曲库" forState:UIControlStateNormal];
    [self.backButton setTitleColor:[UIColor colorWithWhite:1.0 alpha:0.9] forState:UIControlStateNormal];
    self.backButton.titleLabel.font = [UIFont systemFontOfSize:17.0];
    [self.backButton addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.topBar addSubview:self.backButton];

    self.titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.titleLabel.font = [UIFont boldSystemFontOfSize:18.0];
    self.titleLabel.textColor = [UIColor whiteColor];
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.topBar addSubview:self.titleLabel];

    self.subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.subtitleLabel.font = [UIFont systemFontOfSize:12.0];
    self.subtitleLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.65];
    self.subtitleLabel.textAlignment = NSTextAlignmentCenter;
    self.subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.topBar addSubview:self.subtitleLabel];

    self.kindControl = [[UISegmentedControl alloc] initWithItems:@[@"原唱", @"伴奏"]];
    self.kindControl.selectedSegmentIndex = 0;
    [self.kindControl addTarget:self action:@selector(kindChanged) forControlEvents:UIControlEventValueChanged];
    [self.topBar addSubview:self.kindControl];
}

- (void)buildLyricsView {
    self.lyricsView = [[LyricsView alloc] initWithFrame:CGRectZero];
    [self.view addSubview:self.lyricsView];
}

- (void)buildBottomPanel {
    self.bottomPanel = [[UIView alloc] initWithFrame:CGRectZero];
    self.bottomPanel.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    [self.view addSubview:self.bottomPanel];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.statusLabel.font = [UIFont systemFontOfSize:12.5];
    self.statusLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.7];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.bottomPanel addSubview:self.statusLabel];

    self.timeLeftLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.timeLeftLabel.font = [UIFont monospacedDigitSystemFontOfSize:13.0 weight:UIFontWeightRegular];
    self.timeLeftLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.85];
    self.timeLeftLabel.textAlignment = NSTextAlignmentLeft;
    self.timeLeftLabel.text = @"00:00";
    [self.bottomPanel addSubview:self.timeLeftLabel];

    self.timeRightLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.timeRightLabel.font = [UIFont monospacedDigitSystemFontOfSize:13.0 weight:UIFontWeightRegular];
    self.timeRightLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.85];
    self.timeRightLabel.textAlignment = NSTextAlignmentRight;
    self.timeRightLabel.text = @"00:00";
    [self.bottomPanel addSubview:self.timeRightLabel];

    self.progressSlider = [[UISlider alloc] initWithFrame:CGRectZero];
    self.progressSlider.minimumValue = 0.0;
    self.progressSlider.maximumValue = 1.0;
    self.progressSlider.minimumTrackTintColor = [UIColor colorWithRed:1.0 green:0.86 blue:0.35 alpha:1.0];
    self.progressSlider.maximumTrackTintColor = [UIColor colorWithWhite:1.0 alpha:0.25];
    [self.progressSlider addTarget:self action:@selector(sliderValueChanged) forControlEvents:UIControlEventValueChanged];
    [self.progressSlider addTarget:self action:@selector(sliderTouchDown) forControlEvents:UIControlEventTouchDown];
    [self.progressSlider addTarget:self action:@selector(sliderTouchUp) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [self.bottomPanel addSubview:self.progressSlider];

    self.replayButton = [self controlButtonWithTitle:@"重唱 ↺" action:@selector(replayTapped)];
    self.playButton = [self controlButtonWithTitle:@"播放" action:@selector(playTapped)];
    self.stopButton = [self controlButtonWithTitle:@"停止" action:@selector(stopTapped)];
    self.nextButton = [self controlButtonWithTitle:@"切歌" action:@selector(nextTapped)];
    [self.playButton setTitleColor:[UIColor colorWithRed:0.12 green:0.1 blue:0.05 alpha:1.0] forState:UIControlStateNormal];
    self.playButton.backgroundColor = [UIColor colorWithRed:1.0 green:0.86 blue:0.35 alpha:1.0];
    [self.bottomPanel addSubview:self.replayButton];
    [self.bottomPanel addSubview:self.playButton];
    [self.bottomPanel addSubview:self.stopButton];
    [self.bottomPanel addSubview:self.nextButton];
}

- (UIButton *)controlButtonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont boldSystemFontOfSize:17.0];
    button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.13];
    button.layer.cornerRadius = 10.0;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.gradientLayer.frame = self.view.bounds;
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    CGFloat top = self.view.safeAreaInsets.top;
    CGFloat bottomInset = self.view.safeAreaInsets.bottom;

    self.topBar.frame = CGRectMake(0, top, w, kTopBarHeight);
    self.backButton.frame = CGRectMake(12.0, 8.0, 92.0, 40.0);
    CGFloat kindWidth = 156.0;
    self.kindControl.frame = CGRectMake(w - kindWidth - 12.0, 12.0, kindWidth, 32.0);
    CGFloat titleX = 108.0;
    CGFloat titleW = MAX(self.kindControl.frame.origin.x - titleX - 8.0, 100.0);
    self.titleLabel.frame = CGRectMake(titleX, 5.0, titleW, 24.0);
    self.subtitleLabel.frame = CGRectMake(titleX, 29.0, titleW, 18.0);

    CGFloat bottomY = h - kBottomPanelHeight - bottomInset;
    self.bottomPanel.frame = CGRectMake(0, bottomY, w, kBottomPanelHeight + bottomInset);
    self.lyricsView.frame = CGRectMake(0, top + kTopBarHeight, w, MAX(bottomY - top - kTopBarHeight, 0));

    self.statusLabel.frame = CGRectMake(16.0, 6.0, w - 32.0, 18.0);
    self.timeLeftLabel.frame = CGRectMake(16.0, 30.0, 54.0, 28.0);
    self.timeRightLabel.frame = CGRectMake(w - 70.0, 30.0, 54.0, 28.0);
    self.progressSlider.frame = CGRectMake(74.0, 28.0, w - 148.0, 30.0);

    CGFloat gap = 12.0;
    CGFloat margin = 20.0;
    CGFloat buttonW = (w - margin * 2.0 - gap * 3.0) / 4.0;
    CGFloat buttonY = 70.0;
    CGFloat buttonH = 52.0;
    self.replayButton.frame = CGRectMake(margin, buttonY, buttonW, buttonH);
    self.playButton.frame = CGRectMake(margin + (buttonW + gap), buttonY, buttonW, buttonH);
    self.stopButton.frame = CGRectMake(margin + (buttonW + gap) * 2.0, buttonY, buttonW, buttonH);
    self.nextButton.frame = CGRectMake(margin + (buttonW + gap) * 3.0, buttonY, buttonW, buttonH);
}

#pragma mark - Lifecycle

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [UIApplication sharedApplication].idleTimerDisabled = YES; // 歌词屏常亮
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(managerStateChanged:)
                                                 name:DLNAManagerStateDidChangeNotification
                                               object:nil];
    [self refreshFromManager];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:animated];
    [UIApplication sharedApplication].idleTimerDisabled = NO;
    [[NSNotificationCenter defaultCenter] removeObserver:self name:DLNAManagerStateDidChangeNotification object:nil];
}

- (void)managerStateChanged:(NSNotification *)note {
    [self refreshFromManager];
}

#pragma mark - Data sync

- (Song *)displaySong {
    Song *song = [DLNAManager sharedManager].currentSong;
    return song ?: self.initialSong;
}

- (void)refreshFromManager {
    if (!self.isViewLoaded) {
        return; // 视图尚未加载：viewDidLoad 会再同步一次
    }
    DLNAManager *dlna = [DLNAManager sharedManager];
    Song *song = [self displaySong];
    if (!song) {
        return;
    }
    BOOL isCurrentSong = (dlna.currentSong.songId == song.songId);

    if (self.loadedSongId != song.songId) {
        self.loadedSongId = song.songId;
        [self loadLyricsForSong:song];
    }
    if (isCurrentSong) {
        self.currentKind = dlna.currentKind;
    }

    NSString *deviceName = dlna.currentDevice ? [dlna.currentDevice displayName] : @"未选择设备";
    NSString *kindName = (self.currentKind == SongFileKindInst) ? @"伴奏" : @"原唱";
    self.titleLabel.text = song.displayTitle;
    self.subtitleLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@", song.displayArtist, kindName, deviceName];

    // 原唱/伴奏可用性
    NSInteger seg = (self.currentKind == SongFileKindInst) ? 1 : 0;
    if (self.kindControl.selectedSegmentIndex != seg) {
        self.kindControl.selectedSegmentIndex = seg;
    }
    [self.kindControl setEnabled:song.hasVocal forSegmentAtIndex:0];
    [self.kindControl setEnabled:song.hasInst forSegmentAtIndex:1];

    // 状态文字
    DLNAPlaybackState state = isCurrentSong ? dlna.playbackState : DLNAPlaybackStateIdle;
    NSString *status = @"";
    UIColor *statusColor = [UIColor colorWithWhite:1.0 alpha:0.7];
    if (self.casting) {
        status = [NSString stringWithFormat:@"正在投屏到 %@…", deviceName];
    } else {
        switch (state) {
            case DLNAPlaybackStateIdle:
                status = @"未在投屏";
                break;
            case DLNAPlaybackStateTransitioning:
                status = @"电视缓冲中…";
                break;
            case DLNAPlaybackStatePlaying:
                status = [NSString stringWithFormat:@"正在播放 · %@", deviceName];
                break;
            case DLNAPlaybackStatePaused:
                status = @"已暂停";
                break;
            case DLNAPlaybackStateStopped:
                status = @"已停止（点「播放」重新开始）";
                break;
            case DLNAPlaybackStateError:
                status = [NSString stringWithFormat:@"投屏出错：%@", dlna.lastErrorMessage];
                statusColor = [UIColor colorWithRed:1.0 green:0.45 blue:0.4 alpha:1.0];
                break;
        }
    }
    self.statusLabel.text = status;
    self.statusLabel.textColor = statusColor;

    BOOL playing = (!self.casting && isCurrentSong && state == DLNAPlaybackStatePlaying);
    [self.playButton setTitle:(playing ? @"暂停" : @"播放") forState:UIControlStateNormal];

    // 进度与歌词
    NSTimeInterval pos = isCurrentSong ? dlna.position : 0;
    NSTimeInterval dur = isCurrentSong ? dlna.duration : song.duration;
    if (dur <= 0) {
        dur = song.duration;
    }
    self.progressSlider.enabled = (isCurrentSong && dlna.hasActiveMedia && dur > 0);
    if (!self.isSeeking) {
        self.progressSlider.value = (dur > 0) ? (float)(pos / dur) : 0.0f;
        self.progressSlider.maximumValue = 1.0f;
        self.timeLeftLabel.text = [NetworkUtils formatDuration:pos];
    }
    self.timeRightLabel.text = [NetworkUtils formatDuration:dur];
    if (isCurrentSong) {
        [self.lyricsView updateWithTime:pos];
    }
}

- (void)loadLyricsForSong:(Song *)song {
    NSString *lrcPath = [song absoluteLrcPath];
    NSArray<LyricLine *> *lines = lrcPath.length > 0 ? [LyricsParser parseLRCFileAtPath:lrcPath] : @[];
    [self.lyricsView setLines:lines];
    if (lines.count == 0) {
        NSString *placeholder = song.hasLyrics
            ? @"歌词解析为空\n可检查 .lrc 文件格式（需包含 [mm:ss.xx] 时间戳）"
            : @"暂无歌词\n可将同名 .lrc 文件放入 Documents/lrc/ 后重新扫描";
        [self.lyricsView setPlaceholderText:placeholder];
    }
}

#pragma mark - Casting

- (void)castKind:(SongFileKind)kind {
    Song *song = self.initialSong ?: [DLNAManager sharedManager].currentSong;
    if (!song) {
        return;
    }
    self.currentKind = kind;
    self.casting = YES;
    [self refreshFromManager];
    __weak typeof(self) weakSelf = self;
    [[DLNAManager sharedManager] castSong:song kind:kind completion:^(NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        strongSelf.casting = NO;
        [strongSelf refreshFromManager];
        if (error) {
            [strongSelf showErrorAlert:error];
        }
    }];
}

- (void)kindChanged {
    Song *song = [self displaySong];
    if (!song) {
        return;
    }
    SongFileKind kind = (self.kindControl.selectedSegmentIndex == 1) ? SongFileKindInst : SongFileKindVocal;
    if (![song hasFileForKind:kind]) {
        [self refreshFromManager];
        return;
    }
    DLNAManager *dlna = [DLNAManager sharedManager];
    BOOL isCurrentSong = (dlna.currentSong.songId == song.songId);
    DLNAPlaybackState state = dlna.playbackState;
    if (isCurrentSong && dlna.currentKind == kind
        && (state == DLNAPlaybackStatePlaying || state == DLNAPlaybackStatePaused || state == DLNAPlaybackStateTransitioning)) {
        return; // 已是当前播放的音轨
    }
    [self castKind:kind];
}

#pragma mark - Transport actions

- (void)backTapped {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)playTapped {
    DLNAManager *dlna = [DLNAManager sharedManager];
    Song *song = [self displaySong];
    if (!song || self.casting) {
        return;
    }
    BOOL isCurrentSong = (dlna.currentSong.songId == song.songId);
    __weak typeof(self) weakSelf = self;
    if (isCurrentSong && dlna.playbackState == DLNAPlaybackStatePlaying) {
        [dlna pauseWithCompletion:^(NSError *error) {
            if (error) {
                [weakSelf showErrorAlert:error];
            }
        }];
        return;
    }
    if (isCurrentSong && dlna.hasActiveMedia) {
        [dlna playWithCompletion:^(NSError *error) {
            if (error) {
                // 电视可能已丢失会话：重新投屏兜底
                [weakSelf castKind:weakSelf.currentKind];
            }
        }];
        return;
    }
    [self castKind:self.currentKind];
}

- (void)stopTapped {
    __weak typeof(self) weakSelf = self;
    [[DLNAManager sharedManager] stopWithCompletion:^(NSError *error) {
        if (error) {
            [weakSelf showErrorAlert:error];
        }
    }];
}

- (void)replayTapped {
    DLNAManager *dlna = [DLNAManager sharedManager];
    Song *song = [self displaySong];
    if (!song || self.casting) {
        return;
    }
    BOOL isCurrentSong = (dlna.currentSong.songId == song.songId);
    if (!isCurrentSong || !dlna.hasActiveMedia) {
        [self castKind:self.currentKind];
        return;
    }
    __weak typeof(self) weakSelf = self;
    [dlna seekToSeconds:0 completion:^(NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        if (error) {
            [strongSelf showErrorAlert:error];
            return;
        }
        if (dlna.playbackState != DLNAPlaybackStatePlaying) {
            [dlna playWithCompletion:nil];
        }
    }];
}

- (void)nextTapped {
    DLNAManager *dlna = [DLNAManager sharedManager];
    Song *song = [self displaySong];
    if (song && dlna.currentSong.songId == song.songId && dlna.hasActiveMedia) {
        [dlna stopWithCompletion:nil];
    }
    [self.navigationController popViewControllerAnimated:YES];
}

#pragma mark - Slider

- (void)sliderTouchDown {
    self.isSeeking = YES;
}

- (void)sliderValueChanged {
    if (!self.isSeeking) {
        return;
    }
    DLNAManager *dlna = [DLNAManager sharedManager];
    NSTimeInterval dur = dlna.duration > 0 ? dlna.duration : [self displaySong].duration;
    self.timeLeftLabel.text = [NetworkUtils formatDuration:self.progressSlider.value * dur];
}

- (void)sliderTouchUp {
    if (!self.isSeeking) {
        return;
    }
    self.isSeeking = NO;
    DLNAManager *dlna = [DLNAManager sharedManager];
    Song *song = [self displaySong];
    NSTimeInterval dur = dlna.duration > 0 ? dlna.duration : song.duration;
    if (!song || dlna.currentSong.songId != song.songId || !dlna.hasActiveMedia || dur <= 0) {
        [self refreshFromManager];
        return;
    }
    NSTimeInterval target = self.progressSlider.value * dur;
    __weak typeof(self) weakSelf = self;
    [dlna seekToSeconds:target completion:^(NSError *error) {
        if (error) {
            [weakSelf showErrorAlert:error];
        }
        [weakSelf refreshFromManager];
    }];
}

#pragma mark - Error / device picker

- (void)showErrorAlert:(NSError *)error {
    if (!self.isViewLoaded || self.view.window == nil || self.presentedViewController) {
        // 页面可能还在 push 动画中（尚未进入窗口）：稍后重试一次
        __weak typeof(self) weakSelf = self;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            if (strongSelf.isViewLoaded && strongSelf.view.window != nil && !strongSelf.presentedViewController) {
                [strongSelf showErrorAlert:error];
            }
        });
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"投屏失败" message:error.localizedDescription preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"重新选择设备" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [weakSelf presentDevicePicker];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)presentDevicePicker {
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
            [strongSelf castKind:strongSelf.currentKind];
        }];
    };
    picker.onCancel = ^{
        [weakSelf dismissViewControllerAnimated:YES completion:nil];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

@end
