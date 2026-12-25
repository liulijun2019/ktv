//
//  KTVControlBar.m
//  KaraokeCast
//

#import "KTVControlBar.h"
#import "KTVQueueManager.h"
#import "DownloadManager.h"
#import "LocalPlaybackManager.h"
#import "DLNAManager.h"
#import "CrashLogger.h"

const CGFloat kKTVControlBarHeight = 74.0;

@interface KTVControlBar ()
@property (nonatomic, strong) CAGradientLayer *bgLayer;
@property (nonatomic, strong) UIView *coverView;
@property (nonatomic, strong) UILabel *coverLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *stateLabel;
@property (nonatomic, strong) UIButton *outLocalButton;
@property (nonatomic, strong) UIButton *outCastButton;
@property (nonatomic, strong) UIButton *kindButton;
@property (nonatomic, strong) UIButton *replayButton;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic, strong) UIButton *videoButton;
@end

@implementation KTVControlBar

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithRed:0.09 green:0.12 blue:0.23 alpha:1.0];
        _bgLayer = [CAGradientLayer layer];
        _bgLayer.colors = @[(id)[UIColor colorWithRed:0.13 green:0.17 blue:0.33 alpha:1.0].CGColor,
                            (id)[UIColor colorWithRed:0.055 green:0.08 blue:0.16 alpha:1.0].CGColor];
        _bgLayer.startPoint = CGPointMake(0.5, 0.0);
        _bgLayer.endPoint = CGPointMake(0.5, 1.0);
        [self.layer insertSublayer:_bgLayer atIndex:0];

        UIView *line = [[UIView alloc] initWithFrame:CGRectZero];
        line.tag = 99;
        line.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.09];
        [self addSubview:line];

        _coverView = [[UIView alloc] initWithFrame:CGRectZero];
        _coverView.layer.cornerRadius = 12.0;
        _coverView.clipsToBounds = YES;
        [self addSubview:_coverView];
        _coverLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _coverLabel.text = @"♪";
        _coverLabel.font = [UIFont systemFontOfSize:22.0];
        _coverLabel.textColor = [UIColor whiteColor];
        _coverLabel.textAlignment = NSTextAlignmentCenter;
        [_coverView addSubview:_coverLabel];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [UIFont boldSystemFontOfSize:15.5];
        _titleLabel.textColor = [UIColor colorWithWhite:0.95 alpha:1.0];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_titleLabel];

        _stateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _stateLabel.font = [UIFont systemFontOfSize:12.0];
        _stateLabel.textColor = [UIColor colorWithRed:0.6 green:0.65 blue:0.77 alpha:1.0];
        _stateLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_stateLabel];

        _outLocalButton = [self makeOutButtonWithTitle:@"本机"];
        _outCastButton = [self makeOutButtonWithTitle:@"投屏"];
        [_outLocalButton addTarget:self action:@selector(outLocalTapped) forControlEvents:UIControlEventTouchUpInside];
        [_outCastButton addTarget:self action:@selector(outCastTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_outLocalButton];
        [self addSubview:_outCastButton];

        _kindButton = [self makeControlButtonWithTitle:@"原唱/伴奏" action:@selector(kindTapped)];
        _replayButton = [self makeControlButtonWithTitle:@"重唱" action:@selector(replayTapped)];
        _playButton = [self makeControlButtonWithTitle:@"播放" action:@selector(playTapped)];
        _nextButton = [self makeControlButtonWithTitle:@"切歌" action:@selector(nextTapped)];
        _videoButton = [self makeControlButtonWithTitle:@"显示视频" action:@selector(videoTapped)];
        [_playButton setTitleColor:[UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0] forState:UIControlStateNormal];
        [self addSubview:_kindButton];
        [self addSubview:_replayButton];
        [self addSubview:_playButton];
        [self addSubview:_nextButton];
        [self addSubview:_videoButton];

        self.kindButton.titleLabel.numberOfLines = 2;
        self.kindButton.titleLabel.textAlignment = NSTextAlignmentCenter;

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:self selector:@selector(queueChanged:) name:KTVQueueDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(queueChanged:) name:LocalPlaybackManagerStateDidChangeNotification object:nil];
        [nc addObserver:self selector:@selector(queueChanged:) name:DLNAManagerStateDidChangeNotification object:nil];
        [self refresh];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIButton *)makeOutButtonWithTitle:(NSString *)title {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:title forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    button.layer.cornerRadius = 0.0;
    [self addSubview:button];
    return button;
}

- (UIButton *)makeControlButtonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[UIColor colorWithRed:0.81 green:0.84 blue:0.92 alpha:1.0] forState:UIControlStateNormal];
    [button setTitleColor:[UIColor colorWithWhite:0.45 alpha:1.0] forState:UIControlStateDisabled];
    button.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    button.titleLabel.numberOfLines = 2;
    button.titleLabel.textAlignment = NSTextAlignmentCenter;
    button.layer.cornerRadius = 10.0;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return button;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.bgLayer.frame = self.bounds;
    UIView *line = [self viewWithTag:99];
    line.frame = CGRectMake(0, 0, self.bounds.size.width, 1.0);

    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    self.coverView.frame = CGRectMake(14.0, (h - 48.0) / 2.0, 48.0, 48.0);
    self.coverLabel.frame = self.coverView.bounds;

    CGFloat rightX = w - 14.0;
    CGFloat btnW = 62.0;
    CGFloat gap = 4.0;
    // 从右往左摆放控制按钮
    self.videoButton.frame = CGRectMake(rightX - btnW, 0.0, btnW, h);
    rightX -= btnW + gap;
    self.nextButton.frame = CGRectMake(rightX - btnW, 0.0, btnW, h);
    rightX -= btnW + gap;
    self.playButton.frame = CGRectMake(rightX - btnW, 0.0, btnW, h);
    rightX -= btnW + gap;
    self.replayButton.frame = CGRectMake(rightX - btnW, 0.0, btnW, h);
    rightX -= btnW + gap;
    self.kindButton.frame = CGRectMake(rightX - btnW, 0.0, btnW, h);
    rightX -= btnW + 10.0;

    // 输出方式分段 本机|投屏
    CGFloat outW = 54.0;
    self.outCastButton.frame = CGRectMake(rightX - outW, (h - 36.0) / 2.0, outW, 36.0);
    rightX -= outW;
    self.outLocalButton.frame = CGRectMake(rightX - outW, (h - 36.0) / 2.0, outW, 36.0);
    self.outLocalButton.layer.cornerRadius = 10.0;
    self.outLocalButton.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMinXMaxYCorner;
    self.outCastButton.layer.cornerRadius = 10.0;
    self.outCastButton.layer.maskedCorners = kCALayerMaxXMinYCorner | kCALayerMaxXMaxYCorner;
    self.outLocalButton.layer.borderWidth = 1.0;
    self.outCastButton.layer.borderWidth = 1.0;
    rightX -= 10.0;

    CGFloat infoX = 72.0;
    CGFloat infoW = MAX(rightX - infoX, 60.0);
    self.titleLabel.frame = CGRectMake(infoX, 14.0, infoW, 22.0);
    self.stateLabel.frame = CGRectMake(infoX, 38.0, infoW, 18.0);
}

#pragma mark - Refresh

- (void)queueChanged:(NSNotification *)note {
    [self refresh];
}

- (void)styleOutButton:(UIButton *)button selected:(BOOL)selected {
    if (selected) {
        button.backgroundColor = [UIColor colorWithRed:0.545 green:0.424 blue:1.0 alpha:1.0];
        [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        button.layer.borderColor = [UIColor clearColor].CGColor;
    } else {
        button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.05];
        [button setTitleColor:[UIColor colorWithRed:0.68 green:0.72 blue:0.82 alpha:1.0] forState:UIControlStateNormal];
        button.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    }
}

- (void)refresh {
    KTVQueueManager *queue = [KTVQueueManager sharedManager];
    KTVQueueItem *item = queue.currentItem;

    // 封面默认渐变色
    self.coverView.backgroundColor = [UIColor colorWithRed:0.3 green:0.55 blue:0.95 alpha:1.0];

    [self styleOutButton:self.outLocalButton selected:(queue.outputMode == KTVOutputModeLocal)];
    [self styleOutButton:self.outCastButton selected:(queue.outputMode == KTVOutputModeCast)];

    if (!item) {
        self.titleLabel.text = @"未在播放";
        self.stateLabel.text = @"点歌后在此显示正在播放 · 切歌 / 原唱·伴奏 / 重唱 / 显示视频";
        self.stateLabel.textColor = [UIColor colorWithRed:0.6 green:0.65 blue:0.77 alpha:1.0];
        [self.kindButton setTitle:@"原唱/伴奏" forState:UIControlStateNormal];
        [self.playButton setTitle:@"播放" forState:UIControlStateNormal];
        self.kindButton.enabled = NO;
        self.replayButton.enabled = NO;
        self.playButton.enabled = NO;
        self.nextButton.enabled = NO;
        self.videoButton.enabled = NO;
        return;
    }

    self.kindButton.enabled = (item.hasVocal && item.hasInst);
    self.replayButton.enabled = YES;
    self.playButton.enabled = YES;
    self.videoButton.enabled = YES;
    self.nextButton.enabled = (queue.waitingItems.count > 0);

    self.titleLabel.text = [NSString stringWithFormat:@"%@ - %@", item.title ?: @"", item.artist ?: @""];
    NSString *kindName = (item.playingKind == SongFileKindInst) ? @"伴奏" : @"原唱";
    [self.kindButton setTitle:[NSString stringWithFormat:@"%@\n⇄ 切换", kindName] forState:UIControlStateNormal];

    BOOL playing = NO;
    NSString *stateText = @"";
    UIColor *stateColor = [UIColor colorWithRed:0.6 green:0.65 blue:0.77 alpha:1.0];
    if (queue.lastError) {
        stateText = [NSString stringWithFormat:@"播放失败：%@", queue.lastError.localizedDescription ?: @"未知错误"];
        stateColor = [UIColor colorWithRed:1.0 green:0.48 blue:0.52 alpha:1.0];
    } else if (queue.outputMode == KTVOutputModeLocal) {
        LocalPlaybackManager *local = [LocalPlaybackManager sharedManager];
        BOOL isCurrent = (local.currentSong && local.currentSong.songId == item.songId);
        LocalPlaybackState st = isCurrent ? local.state : LocalPlaybackStateIdle;
        if (st == LocalPlaybackStateBuffering) {
            stateText = @"正在本机加载…";
        } else if (st == LocalPlaybackStatePlaying) {
            stateText = [NSString stringWithFormat:@"本机播放中 · %@", kindName];
            stateColor = [UIColor colorWithRed:0.24 green:0.86 blue:0.59 alpha:1.0];
            playing = YES;
        } else if (st == LocalPlaybackStatePaused) {
            stateText = [NSString stringWithFormat:@"已暂停 · 本机 · %@", kindName];
        } else if (st == LocalPlaybackStateStopped) {
            stateText = @"已停止 · 本机（点「播放」重新开始）";
        } else if (st == LocalPlaybackStateError) {
            stateText = [NSString stringWithFormat:@"播放出错：%@", local.lastErrorMessage ?: @""];
            stateColor = [UIColor colorWithRed:1.0 green:0.48 blue:0.52 alpha:1.0];
        } else {
            stateText = @"未在播放";
        }
    } else {
        DLNAManager *dlna = [DLNAManager sharedManager];
        BOOL isCurrent = (dlna.currentSong && dlna.currentSong.songId == item.songId);
        DLNAPlaybackState st = isCurrent ? dlna.playbackState : DLNAPlaybackStateIdle;
        NSString *device = queue.deviceName;
        if (st == DLNAPlaybackStateTransitioning) {
            stateText = [NSString stringWithFormat:@"正在投屏到 %@…", device];
        } else if (st == DLNAPlaybackStatePlaying) {
            stateText = [NSString stringWithFormat:@"投屏播放中 · %@ · %@", kindName, device];
            stateColor = [UIColor colorWithRed:0.24 green:0.86 blue:0.59 alpha:1.0];
            playing = YES;
        } else if (st == DLNAPlaybackStatePaused) {
            stateText = [NSString stringWithFormat:@"已暂停 · 投屏 · %@", device];
        } else if (st == DLNAPlaybackStateStopped) {
            stateText = [NSString stringWithFormat:@"已停止 · %@（点「播放」重新开始）", device];
        } else if (st == DLNAPlaybackStateError) {
            stateText = [NSString stringWithFormat:@"投屏出错：%@", dlna.lastErrorMessage ?: @""];
            stateColor = [UIColor colorWithRed:1.0 green:0.48 blue:0.52 alpha:1.0];
        } else {
            stateText = [NSString stringWithFormat:@"未在投屏 · %@", device];
        }
    }
    NSArray<KTVQueueItem *> *waiting = queue.waitingItems;
    if (waiting.count > 0) {
        stateText = [stateText stringByAppendingFormat:@" ｜ 下一首：%@", waiting[0].title ?: @""];
    }
    self.stateLabel.text = stateText;
    self.stateLabel.textColor = stateColor;
    [self.playButton setTitle:(playing ? @"暂停" : @"播放") forState:UIControlStateNormal];
    self.playButton.backgroundColor = playing ? [UIColor colorWithWhite:1.0 alpha:0.10] : [UIColor clearColor];
}

#pragma mark - Actions

- (void)outLocalTapped {
    [[KTVQueueManager sharedManager] setOutputMode:KTVOutputModeLocal completion:nil];
}

- (void)outCastTapped {
    [[KTVQueueManager sharedManager] setOutputMode:KTVOutputModeCast completion:nil];
}

- (void)kindTapped {
    [[KTVQueueManager sharedManager] toggleKindForCurrent];
}

- (void)replayTapped {
    [[KTVQueueManager sharedManager] replayCurrent];
}

- (void)playTapped {
    [[KTVQueueManager sharedManager] togglePlayPause];
}

- (void)nextTapped {
    [[KTVQueueManager sharedManager] nextSong];
}

- (void)videoTapped {
    [CrashLogger logStep:@"controlBar 显示视频 tapped"];
    [[NSNotificationCenter defaultCenter] postNotificationName:KTVShowPlayerNotification object:nil];
}

@end
