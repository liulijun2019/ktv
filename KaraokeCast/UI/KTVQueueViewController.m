//
//  KTVQueueViewController.m
//  KaraokeCast
//

#import "KTVQueueViewController.h"
#import "KTVQueueManager.h"
#import "DownloadManager.h"
#import "LocalPlaybackManager.h"
#import "DLNAManager.h"
#import "NetworkUtils.h"
#import "CrashLogger.h"

@interface KTVQueueViewController ()
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UIButton *clearButton;

@property (nonatomic, strong) UIView *nowCard;
@property (nonatomic, strong) UIView *poster;
@property (nonatomic, strong) UILabel *posterBadge;
@property (nonatomic, strong) UILabel *posterTitle;
@property (nonatomic, strong) UIButton *posterFsButton;
@property (nonatomic, strong) UILabel *nowTitle;
@property (nonatomic, strong) UILabel *nowSub;
@property (nonatomic, strong) UILabel *nowState;
@property (nonatomic, strong) UIView *progTrack;
@property (nonatomic, strong) UIView *progFill;
@property (nonatomic, strong) UILabel *nowTime;
@property (nonatomic, strong) UIButton *nowReplayButton;
@property (nonatomic, strong) UIButton *nowPlayButton;
@property (nonatomic, strong) UIButton *nowNextButton;
@property (nonatomic, strong) UIButton *nowKindButton;
@property (nonatomic, strong) UIButton *nowVideoButton;

@property (nonatomic, strong) UIScrollView *listScroll;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray<KTVQueueItem *> *waitingSnapshot;
@end

@implementation KTVQueueViewController

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.035 green:0.05 blue:0.10 alpha:1.0];

    self.titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.titleLabel.font = [UIFont boldSystemFontOfSize:19.0];
    self.titleLabel.textColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    [self.view addSubview:self.titleLabel];

    self.hintLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.hintLabel.font = [UIFont systemFontOfSize:12.0];
    self.hintLabel.textColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
    self.hintLabel.text = @"按列表顺序一首一首播放 · 置顶=下一首播放 · 删除正在播放自动切下一首";
    [self.view addSubview:self.hintLabel];

    self.clearButton = [self makePillButtonWithTitle:@"清空" color:[UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0]];
    [self.clearButton addTarget:self action:@selector(clearTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.clearButton];

    [self buildNowCard];

    self.listScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.listScroll.showsVerticalScrollIndicator = YES;
    self.listScroll.alwaysBounceVertical = YES;
    [self.view addSubview:self.listScroll];

    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.font = [UIFont systemFontOfSize:15.0];
    self.emptyLabel.textColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
    [self.listScroll addSubview:self.emptyLabel];

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(queueChanged:) name:KTVQueueDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(playbackChanged:) name:LocalPlaybackManagerStateDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(playbackChanged:) name:DLNAManagerStateDidChangeNotification object:nil];

    [self reloadAll];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - UI helpers

- (UIButton *)makePillButtonWithTitle:(NSString *)title color:(UIColor *)color {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:color forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    button.layer.cornerRadius = 10.0;
    button.layer.borderWidth = 1.0;
    button.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    return button;
}

- (void)buildNowCard {
    self.nowCard = [[UIView alloc] initWithFrame:CGRectZero];
    self.nowCard.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    self.nowCard.layer.cornerRadius = 20.0;
    self.nowCard.layer.borderWidth = 1.0;
    self.nowCard.layer.borderColor = [UIColor colorWithRed:0.63 green:0.55 blue:1.0 alpha:0.45].CGColor;
    self.nowCard.clipsToBounds = YES;
    [self.view addSubview:self.nowCard];

    self.poster = [[UIView alloc] initWithFrame:CGRectZero];
    self.poster.layer.cornerRadius = 14.0;
    self.poster.clipsToBounds = YES;
    self.poster.backgroundColor = [UIColor colorWithRed:0.3 green:0.55 blue:0.95 alpha:1.0];
    self.poster.userInteractionEnabled = YES;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(posterTapped)];
    [self.poster addGestureRecognizer:tap];
    [self.nowCard addSubview:self.poster];

    self.posterBadge = [[UILabel alloc] initWithFrame:CGRectZero];
    self.posterBadge.font = [UIFont boldSystemFontOfSize:11.0];
    self.posterBadge.textColor = [UIColor whiteColor];
    self.posterBadge.textAlignment = NSTextAlignmentCenter;
    self.posterBadge.backgroundColor = [UIColor colorWithWhite:0 alpha:0.42];
    self.posterBadge.layer.cornerRadius = 10.0;
    self.posterBadge.clipsToBounds = YES;
    [self.poster addSubview:self.posterBadge];

    self.posterTitle = [[UILabel alloc] initWithFrame:CGRectZero];
    self.posterTitle.font = [UIFont boldSystemFontOfSize:24.0];
    self.posterTitle.textColor = [UIColor whiteColor];
    self.posterTitle.textAlignment = NSTextAlignmentCenter;
    self.posterTitle.numberOfLines = 2;
    self.posterTitle.userInteractionEnabled = NO;
    [self.poster addSubview:self.posterTitle];

    self.posterFsButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [self.posterFsButton setTitle:@"⛶ 全屏" forState:UIControlStateNormal];
    [self.posterFsButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    self.posterFsButton.titleLabel.font = [UIFont boldSystemFontOfSize:11.5];
    self.posterFsButton.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    self.posterFsButton.layer.cornerRadius = 8.0;
    self.posterFsButton.layer.borderWidth = 1.0;
    self.posterFsButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.3].CGColor;
    [self.posterFsButton addTarget:self action:@selector(videoTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.poster addSubview:self.posterFsButton];

    self.nowTitle = [[UILabel alloc] initWithFrame:CGRectZero];
    self.nowTitle.font = [UIFont boldSystemFontOfSize:17.0];
    self.nowTitle.textColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    self.nowTitle.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.nowCard addSubview:self.nowTitle];

    self.nowSub = [[UILabel alloc] initWithFrame:CGRectZero];
    self.nowSub.font = [UIFont systemFontOfSize:12.5];
    self.nowSub.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
    self.nowSub.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.nowCard addSubview:self.nowSub];

    self.nowState = [[UILabel alloc] initWithFrame:CGRectZero];
    self.nowState.font = [UIFont boldSystemFontOfSize:12.5];
    self.nowState.textColor = [UIColor colorWithRed:0.24 green:0.86 blue:0.59 alpha:1.0];
    self.nowState.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.nowCard addSubview:self.nowState];

    self.progTrack = [[UIView alloc] initWithFrame:CGRectZero];
    self.progTrack.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    self.progTrack.layer.cornerRadius = 3.0;
    self.progTrack.clipsToBounds = YES;
    [self.nowCard addSubview:self.progTrack];
    self.progFill = [[UIView alloc] initWithFrame:CGRectZero];
    self.progFill.backgroundColor = [UIColor colorWithRed:0.545 green:0.424 blue:1.0 alpha:1.0];
    [self.progTrack addSubview:self.progFill];

    self.nowTime = [[UILabel alloc] initWithFrame:CGRectZero];
    self.nowTime.font = [UIFont monospacedDigitSystemFontOfSize:11.5 weight:UIFontWeightRegular];
    self.nowTime.textColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
    self.nowTime.textAlignment = NSTextAlignmentRight;
    [self.nowCard addSubview:self.nowTime];

    self.nowReplayButton = [self makeNowButtonWithTitle:@"重唱" color:[UIColor colorWithWhite:0.92 alpha:1.0]];
    self.nowPlayButton = [self makeNowButtonWithTitle:@"播放" color:[UIColor colorWithRed:0.17 green:0.11 blue:0.02 alpha:1.0]];
    self.nowPlayButton.backgroundColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0];
    self.nowNextButton = [self makeNowButtonWithTitle:@"切歌" color:[UIColor whiteColor]];
    self.nowNextButton.backgroundColor = [UIColor colorWithRed:0.545 green:0.424 blue:1.0 alpha:1.0];
    self.nowKindButton = [self makeNowButtonWithTitle:@"伴奏 ⇄" color:[UIColor colorWithWhite:0.92 alpha:1.0]];
    self.nowVideoButton = [self makeNowButtonWithTitle:@"显示视频" color:[UIColor colorWithWhite:0.92 alpha:1.0]];
    [self.nowCard addSubview:self.nowReplayButton];
    [self.nowCard addSubview:self.nowPlayButton];
    [self.nowCard addSubview:self.nowNextButton];
    [self.nowCard addSubview:self.nowKindButton];
    [self.nowCard addSubview:self.nowVideoButton];

    [self.nowReplayButton addTarget:self action:@selector(replayTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.nowPlayButton addTarget:self action:@selector(playTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.nowNextButton addTarget:self action:@selector(nextTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.nowKindButton addTarget:self action:@selector(kindTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.nowVideoButton addTarget:self action:@selector(videoTapped) forControlEvents:UIControlEventTouchUpInside];
}

- (UIButton *)makeNowButtonWithTitle:(NSString *)title color:(UIColor *)color {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:color forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.07];
    button.layer.cornerRadius = 11.0;
    button.layer.borderWidth = 1.0;
    button.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;
    return button;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    CGFloat top = MAX(self.view.safeAreaInsets.top, 20.0) + 10.0;

    self.titleLabel.frame = CGRectMake(18.0, top, w - 140.0, 30.0);
    self.clearButton.frame = CGRectMake(w - 94.0, top + 2.0, 78.0, 34.0);
    self.hintLabel.frame = CGRectMake(18.0, top + 34.0, w - 36.0, 18.0);

    CGFloat bodyTop = top + 64.0;
    CGFloat bodyH = h - bodyTop - 16.0;
    CGFloat cardW = 306.0;
    self.nowCard.frame = CGRectMake(16.0, bodyTop, cardW, bodyH);
    [self layoutNowCard];

    CGFloat listX = 16.0 + cardW + 14.0;
    self.listScroll.frame = CGRectMake(listX, bodyTop, w - listX - 16.0, bodyH);
}

- (void)layoutNowCard {
    CGFloat w = self.nowCard.bounds.size.width;
    CGFloat h = self.nowCard.bounds.size.height;
    CGFloat pad = 12.0;
    CGFloat posterH = 168.0;
    self.poster.frame = CGRectMake(pad, pad, w - pad * 2.0, posterH);
    self.posterBadge.frame = CGRectMake(self.poster.bounds.size.width - 112.0, 10.0, 102.0, 22.0);
    self.posterTitle.frame = CGRectMake(14.0, (posterH - 64.0) / 2.0, self.poster.bounds.size.width - 28.0, 64.0);
    self.posterFsButton.frame = CGRectMake(self.poster.bounds.size.width - 72.0, posterH - 36.0, 62.0, 26.0);

    CGFloat y = pad + posterH + 10.0;
    self.nowTitle.frame = CGRectMake(pad + 2.0, y, w - pad * 2.0 - 4.0, 22.0);
    y += 25.0;
    self.nowSub.frame = CGRectMake(pad + 2.0, y, w - pad * 2.0 - 4.0, 18.0);
    y += 22.0;
    self.nowState.frame = CGRectMake(pad + 2.0, y, w - pad * 2.0 - 4.0, 18.0);
    y += 26.0;
    self.progTrack.frame = CGRectMake(pad + 2.0, y, w - pad * 2.0 - 4.0, 6.0);
    [self layoutProgressFill];
    y += 10.0;
    self.nowTime.frame = CGRectMake(pad + 2.0, y, w - pad * 2.0 - 4.0, 16.0);
    y += 24.0;

    CGFloat gap = 8.0;
    CGFloat btnW = (w - pad * 2.0 - gap * 2.0) / 3.0;
    self.nowReplayButton.frame = CGRectMake(pad, y, btnW, 40.0);
    self.nowPlayButton.frame = CGRectMake(pad + btnW + gap, y, btnW, 40.0);
    self.nowNextButton.frame = CGRectMake(pad + (btnW + gap) * 2.0, y, btnW, 40.0);
    y += 48.0;
    CGFloat halfW = (w - pad * 2.0 - gap) / 2.0;
    self.nowKindButton.frame = CGRectMake(pad, y, halfW, 38.0);
    self.nowVideoButton.frame = CGRectMake(pad + halfW + gap, y, halfW, 38.0);
}

- (void)layoutProgressFill {
    KTVQueueItem *item = [KTVQueueManager sharedManager].currentItem;
    CGFloat ratio = [self progressRatioForItem:item];
    CGFloat trackW = self.progTrack.bounds.size.width;
    self.progFill.frame = CGRectMake(0.0, 0.0, trackW * ratio, self.progTrack.bounds.size.height);
}

- (CGFloat)progressRatioForItem:(KTVQueueItem *)item {
    if (!item) {
        return 0.0;
    }
    KTVQueueManager *queue = [KTVQueueManager sharedManager];
    NSTimeInterval pos = 0.0, dur = item.duration;
    if (queue.outputMode == KTVOutputModeLocal) {
        LocalPlaybackManager *local = [LocalPlaybackManager sharedManager];
        if (local.currentSong && local.currentSong.songId == item.songId) {
            pos = local.position;
            if (local.duration > 0) dur = local.duration;
        }
    } else {
        DLNAManager *dlna = [DLNAManager sharedManager];
        if (dlna.currentSong && dlna.currentSong.songId == item.songId) {
            pos = dlna.position;
            if (dlna.duration > 0) dur = dlna.duration;
        }
    }
    if (dur <= 0) {
        return 0.0;
    }
    return (CGFloat)MAX(0.0, MIN(1.0, pos / dur));
}

#pragma mark - Data

- (void)queueChanged:(NSNotification *)note {
    [self reloadAll];
}

- (void)playbackChanged:(NSNotification *)note {
    [self updateNowProgress];
}

- (void)reloadAll {
    KTVQueueManager *queue = [KTVQueueManager sharedManager];
    self.waitingSnapshot = queue.waitingItems;
    self.titleLabel.text = [NSString stringWithFormat:@"已点列表 · %lu 首", (unsigned long)queue.queuedCount];
    [self rebuildList];
    [self refreshNowCard];
    [self.view setNeedsLayout];
}

- (void)refreshNowCard {
    KTVQueueManager *queue = [KTVQueueManager sharedManager];
    KTVQueueItem *item = queue.currentItem;
    if (!item) {
        self.posterBadge.text = @"未播放";
        self.posterTitle.text = @"还没有正在播放";
        self.posterFsButton.hidden = YES;
        self.nowTitle.text = @"KTV 点歌台";
        self.nowSub.text = @"去点歌台或搜歌里点一首吧";
        self.nowState.text = @"点歌后会自动加入此列表并开始播放";
        self.nowState.textColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
        [self.nowReplayButton setTitle:@"重唱" forState:UIControlStateNormal];
        [self.nowPlayButton setTitle:@"播放" forState:UIControlStateNormal];
        self.nowReplayButton.enabled = NO;
        self.nowPlayButton.enabled = NO;
        self.nowNextButton.enabled = NO;
        self.nowKindButton.enabled = NO;
        self.nowVideoButton.enabled = NO;
        self.nowTime.text = @"00:00 / 00:00";
        [self layoutProgressFill];
        return;
    }
    self.posterFsButton.hidden = NO;
    self.nowReplayButton.enabled = YES;
    self.nowPlayButton.enabled = YES;
    self.nowNextButton.enabled = YES;
    self.nowKindButton.enabled = (item.hasVocal && item.hasInst);
    self.nowVideoButton.enabled = YES;

    NSString *kindName = (item.playingKind == SongFileKindInst) ? @"伴奏" : @"原唱";
    NSString *target = (queue.outputMode == KTVOutputModeLocal) ? @"本机播放" : [NSString stringWithFormat:@"投屏 · %@", queue.deviceName];
    self.posterBadge.text = target;
    self.posterTitle.text = item.title;
    self.nowTitle.text = [NSString stringWithFormat:@"%@ - %@", item.title ?: @"", item.artist ?: @""];
    self.nowSub.text = [NSString stringWithFormat:@"%@ · 已点共 %lu 首", kindName, (unsigned long)queue.queuedCount];

    BOOL playing = NO;
    NSString *stateText = @"";
    UIColor *stateColor = [UIColor colorWithRed:0.24 green:0.86 blue:0.59 alpha:1.0];
    if (queue.lastError) {
        stateText = [NSString stringWithFormat:@"播放失败：%@", queue.lastError.localizedDescription ?: @"未知错误"];
        stateColor = [UIColor colorWithRed:1.0 green:0.48 blue:0.52 alpha:1.0];
    } else if (queue.outputMode == KTVOutputModeLocal) {
        LocalPlaybackManager *local = [LocalPlaybackManager sharedManager];
        BOOL isCurrent = (local.currentSong && local.currentSong.songId == item.songId);
        LocalPlaybackState st = isCurrent ? local.state : LocalPlaybackStateIdle;
        if (st == LocalPlaybackStateBuffering) {
            stateText = @"本机加载中…";
        } else if (st == LocalPlaybackStatePlaying) {
            stateText = [NSString stringWithFormat:@"正在播放 · 本机 · %@", kindName];
            playing = YES;
        } else if (st == LocalPlaybackStatePaused) {
            stateText = [NSString stringWithFormat:@"已暂停 · %@", kindName];
        } else if (st == LocalPlaybackStateStopped) {
            stateText = @"已停止（点「播放」重新开始）";
            stateColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
        } else if (st == LocalPlaybackStateError) {
            stateText = [NSString stringWithFormat:@"播放出错：%@", local.lastErrorMessage ?: @""];
            stateColor = [UIColor colorWithRed:1.0 green:0.48 blue:0.52 alpha:1.0];
        } else {
            stateText = @"未在播放";
            stateColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
        }
    } else {
        DLNAManager *dlna = [DLNAManager sharedManager];
        BOOL isCurrent = (dlna.currentSong && dlna.currentSong.songId == item.songId);
        DLNAPlaybackState st = isCurrent ? dlna.playbackState : DLNAPlaybackStateIdle;
        if (st == DLNAPlaybackStateTransitioning) {
            stateText = [NSString stringWithFormat:@"正在投屏到 %@…", queue.deviceName];
        } else if (st == DLNAPlaybackStatePlaying) {
            stateText = [NSString stringWithFormat:@"正在播放 · 投屏 %@ · %@", queue.deviceName, kindName];
            playing = YES;
        } else if (st == DLNAPlaybackStatePaused) {
            stateText = [NSString stringWithFormat:@"已暂停 · 投屏 %@", queue.deviceName];
        } else if (st == DLNAPlaybackStateStopped) {
            stateText = @"已停止（点「播放」重新开始）";
            stateColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
        } else if (st == DLNAPlaybackStateError) {
            stateText = [NSString stringWithFormat:@"投屏出错：%@", dlna.lastErrorMessage ?: @""];
            stateColor = [UIColor colorWithRed:1.0 green:0.48 blue:0.52 alpha:1.0];
        } else {
            stateText = [NSString stringWithFormat:@"未在投屏 · %@", queue.deviceName];
            stateColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
        }
    }
    self.nowState.text = stateText;
    self.nowState.textColor = stateColor;
    [self.nowPlayButton setTitle:(playing ? @"暂停" : @"播放") forState:UIControlStateNormal];
    [self.nowKindButton setTitle:[NSString stringWithFormat:@"%@ ⇄", kindName] forState:UIControlStateNormal];
    [self updateNowProgress];
}

- (void)updateNowProgress {
    KTVQueueItem *item = [KTVQueueManager sharedManager].currentItem;
    if (!item) {
        return;
    }
    [self layoutProgressFill];
    KTVQueueManager *queue = [KTVQueueManager sharedManager];
    NSTimeInterval pos = 0.0, dur = item.duration;
    if (queue.outputMode == KTVOutputModeLocal) {
        LocalPlaybackManager *local = [LocalPlaybackManager sharedManager];
        if (local.currentSong && local.currentSong.songId == item.songId) {
            pos = local.position;
            if (local.duration > 0) dur = local.duration;
        }
    } else {
        DLNAManager *dlna = [DLNAManager sharedManager];
        if (dlna.currentSong && dlna.currentSong.songId == item.songId) {
            pos = dlna.position;
            if (dlna.duration > 0) dur = dlna.duration;
        }
    }
    self.nowTime.text = [NSString stringWithFormat:@"%@ / %@", [NetworkUtils formatDuration:pos], [NetworkUtils formatDuration:dur]];
}

#pragma mark - List rows

- (void)rebuildList {
    for (UIView *sub in [self.listScroll.subviews copy]) {
        if (sub != self.emptyLabel) {
            [sub removeFromSuperview];
        }
    }
    NSArray<KTVQueueItem *> *waiting = self.waitingSnapshot;
    CGFloat w = self.listScroll.bounds.size.width;
    if (w <= 0) {
        w = 600.0;
    }
    if (waiting.count == 0) {
        self.emptyLabel.hidden = NO;
        self.emptyLabel.text = ([KTVQueueManager sharedManager].currentItem != nil)
            ? @"已点列表里没有等待的歌曲了\n\n去点歌台再点几首吧，当前播放结束后会自动停止"
            : @"还没有点歌\n\n去点歌台或「搜歌」里点一首歌\n会加入到已点列表，按顺序一首一首播放";
        self.emptyLabel.frame = CGRectMake(20.0, 40.0, w - 40.0, 140.0);
        self.listScroll.contentSize = CGSizeMake(w, 220.0);
        return;
    }
    self.emptyLabel.hidden = YES;
    CGFloat rowH = 84.0;
    CGFloat gap = 9.0;
    for (NSUInteger i = 0; i < waiting.count; i++) {
        UIView *row = [self buildRowForItem:waiting[i] index:i width:w height:rowH];
        row.frame = CGRectMake(0.0, (CGFloat)i * (rowH + gap), w, rowH);
        [self.listScroll addSubview:row];
    }
    CGFloat contentH = waiting.count * (rowH + gap);
    self.listScroll.contentSize = CGSizeMake(w, contentH);
}

- (UIView *)buildRowForItem:(KTVQueueItem *)item index:(NSUInteger)index width:(CGFloat)w height:(CGFloat)h {
    UIView *row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, h)];
    row.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    row.layer.cornerRadius = 14.0;
    row.layer.borderWidth = 1.0;
    row.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.09].CGColor;
    row.tag = (NSInteger)index;
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(rowTapped:)];
    [row addGestureRecognizer:tap];

    UILabel *indexLabel = [[UILabel alloc] initWithFrame:CGRectMake(8.0, 0.0, 28.0, h)];
    indexLabel.text = [NSString stringWithFormat:@"%lu", (unsigned long)(index + 1)];
    indexLabel.font = [UIFont boldSystemFontOfSize:15.0];
    indexLabel.textColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
    indexLabel.textAlignment = NSTextAlignmentCenter;
    indexLabel.userInteractionEnabled = NO;
    [row addSubview:indexLabel];

    UIView *cover = [[UIView alloc] initWithFrame:CGRectMake(40.0, (h - 48.0) / 2.0, 48.0, 48.0)];
    cover.backgroundColor = [UIColor colorWithRed:0.3 green:0.55 blue:0.95 alpha:1.0];
    cover.layer.cornerRadius = 11.0;
    cover.userInteractionEnabled = NO;
    UILabel *coverLabel = [[UILabel alloc] initWithFrame:cover.bounds];
    coverLabel.text = @"♪";
    coverLabel.font = [UIFont systemFontOfSize:21.0];
    coverLabel.textColor = [UIColor whiteColor];
    coverLabel.textAlignment = NSTextAlignmentCenter;
    [cover addSubview:coverLabel];
    [row addSubview:cover];

    CGFloat actsW = 164.0;
    CGFloat infoX = 98.0;
    CGFloat infoW = MAX(w - infoX - actsW - 10.0, 80.0);

    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(infoX, 10.0, infoW, 22.0)];
    title.text = [NSString stringWithFormat:@"%@ - %@", item.title ?: @"", item.artist ?: @""];
    title.font = [UIFont boldSystemFontOfSize:15.5];
    title.textColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    title.userInteractionEnabled = NO;
    [row addSubview:title];

    UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(infoX, 34.0, infoW, 17.0)];
    NSString *ext = [item.mediaExtension lowercaseString];
    NSString *mediaTag = [ext isEqualToString:@"mp3"] ? @"音频" : [NSString stringWithFormat:@"视频·%@", [ext uppercaseString]];
    sub.text = [NSString stringWithFormat:@"%@ · 原唱/伴奏 · %@", [NetworkUtils formatDuration:item.duration], mediaTag];
    sub.font = [UIFont systemFontOfSize:12.0];
    sub.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
    sub.lineBreakMode = NSLineBreakByTruncatingTail;
    sub.userInteractionEnabled = NO;
    [row addSubview:sub];

    UILabel *state = [[UILabel alloc] initWithFrame:CGRectMake(infoX, 55.0, infoW, 18.0)];
    state.font = [UIFont boldSystemFontOfSize:12.0];
    if (!item.ready) {
        state.text = [NSString stringWithFormat:@"下载中…%@", (index == 0 ? @"（下载完成后自动播放）" : @"")];
        state.textColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0];
    } else if (index == 0) {
        state.text = @"下一首";
        state.textColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0];
    } else {
        state.text = @"等待中";
        state.textColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
    }
    state.userInteractionEnabled = NO;
    [row addSubview:state];

    UIButton *pin = [UIButton buttonWithType:UIButtonTypeCustom];
    [pin setTitle:@"↑ 置顶" forState:UIControlStateNormal];
    [pin setTitleColor:[UIColor colorWithRed:0.86 green:0.89 blue:0.96 alpha:1.0] forState:UIControlStateNormal];
    pin.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    pin.frame = CGRectMake(w - actsW - 4.0, (h - 34.0) / 2.0, 74.0, 34.0);
    pin.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    pin.layer.cornerRadius = 10.0;
    pin.layer.borderWidth = 1.0;
    pin.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    pin.tag = (NSInteger)index;
    [pin addTarget:self action:@selector(pinTapped:) forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:pin];

    UIButton *del = [UIButton buttonWithType:UIButtonTypeCustom];
    [del setTitle:@"删除" forState:UIControlStateNormal];
    [del setTitleColor:[UIColor colorWithRed:1.0 green:0.45 blue:0.48 alpha:1.0] forState:UIControlStateNormal];
    del.titleLabel.font = [UIFont boldSystemFontOfSize:12.5];
    del.frame = CGRectMake(w - 82.0, (h - 34.0) / 2.0, 74.0, 34.0);
    del.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    del.layer.cornerRadius = 10.0;
    del.layer.borderWidth = 1.0;
    del.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.16].CGColor;
    del.tag = (NSInteger)index;
    [del addTarget:self action:@selector(delTapped:) forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:del];

    return row;
}

#pragma mark - Actions

- (void)posterTapped {
    [self videoTapped];
}

- (void)videoTapped {
    if (![KTVQueueManager sharedManager].currentItem) {
        return;
    }
    [CrashLogger logStep:@"queue page 全屏 tapped"];
    [[NSNotificationCenter defaultCenter] postNotificationName:KTVShowPlayerNotification object:nil];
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

- (void)kindTapped {
    [[KTVQueueManager sharedManager] toggleKindForCurrent];
}

- (void)clearTapped {
    if ([KTVQueueManager sharedManager].waitingItems.count == 0) {
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清空已点"
                                                                   message:@"确定清空等待播放的歌曲吗？（正在播放的不受影响）"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"清空" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[KTVQueueManager sharedManager] clearWaitingItems];
        [weakSelf reloadAll];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)pinTapped:(UIButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)self.waitingSnapshot.count) {
        return;
    }
    KTVQueueItem *item = self.waitingSnapshot[(NSUInteger)idx];
    [[KTVQueueManager sharedManager] pinItemWithId:item.qid];
}

- (void)delTapped:(UIButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)self.waitingSnapshot.count) {
        return;
    }
    KTVQueueItem *item = self.waitingSnapshot[(NSUInteger)idx];
    [[KTVQueueManager sharedManager] deleteItemWithId:item.qid];
}

- (void)rowTapped:(UITapGestureRecognizer *)recognizer {
    NSInteger idx = recognizer.view.tag;
    if (idx < 0 || idx >= (NSInteger)self.waitingSnapshot.count) {
        return;
    }
    KTVQueueItem *item = self.waitingSnapshot[(NSUInteger)idx];
    if (!item.ready) {
        return;
    }
    [[KTVQueueManager sharedManager] playItemWithId:item.qid];
}

@end
