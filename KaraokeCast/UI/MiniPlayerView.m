//
//  MiniPlayerView.m
//  KaraokeCast
//

#import "MiniPlayerView.h"
#import "CoverLoader.h"
#import "DLNAManager.h"
#include <math.h>

const CGFloat kMiniPlayerHeight = 56.0;

@interface MiniPlayerView () <UIGestureRecognizerDelegate>
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *stateLabel;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, assign) NSInteger currentSongId;
@property (nonatomic, strong) Song *currentSong;
@end

@implementation MiniPlayerView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor colorWithRed:0.11 green:0.13 blue:0.22 alpha:1.0];
        self.hidden = YES;
        _currentSongId = 0;

        _coverView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 4.0;
        _coverView.backgroundColor = [UIColor colorWithWhite:0.25 alpha:1.0];
        [self addSubview:_coverView];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
        _titleLabel.textColor = [UIColor whiteColor];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_titleLabel];

        _stateLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _stateLabel.font = [UIFont systemFontOfSize:12.0];
        _stateLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.7];
        _stateLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_stateLabel];

        _playButton = [UIButton buttonWithType:UIButtonTypeSystem];
        _playButton.titleLabel.font = [UIFont systemFontOfSize:22.0];
        [_playButton setTitleColor:[UIColor colorWithRed:1.0 green:0.86 blue:0.35 alpha:1.0] forState:UIControlStateNormal];
        _playButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
        _playButton.layer.cornerRadius = 8.0;
        [_playButton addTarget:self action:@selector(playTapped) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_playButton];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(barTapped)];
        tap.delegate = self;
        [self addGestureRecognizer:tap];

        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(managerStateChanged:)
                                                     name:DLNAManagerStateDidChangeNotification
                                                   object:nil];
        [self refresh];
    }
    return self;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = self.bounds.size.height;
    CGFloat w = self.bounds.size.width;
    self.coverView.frame = CGRectMake(12.0, (h - 40.0) / 2.0, 40.0, 40.0);
    self.playButton.frame = CGRectMake(w - 68.0, (h - 40.0) / 2.0, 56.0, 40.0);
    CGFloat textX = 62.0;
    CGFloat textW = MAX(self.playButton.frame.origin.x - textX - 8.0, 40.0);
    self.titleLabel.frame = CGRectMake(textX, 7.0, textW, 22.0);
    self.stateLabel.frame = CGRectMake(textX, 29.0, textW, 18.0);
}

#pragma mark - Gesture

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    // 播放/暂停按钮的点击不触发进入歌词屏
    UIView *view = touch.view;
    while (view) {
        if (view == self.playButton) {
            return NO;
        }
        view = view.superview;
    }
    return YES;
}

- (void)barTapped {
    if (self.onTap) {
        self.onTap();
    }
}

- (void)managerStateChanged:(NSNotification *)note {
    [self refresh];
}

- (void)playTapped {
    DLNAManager *dlna = [DLNAManager sharedManager];
    Song *song = dlna.currentSong;
    if (!song) {
        return;
    }
    if (dlna.playbackState == DLNAPlaybackStatePlaying) {
        [dlna pauseWithCompletion:nil];
    } else if (dlna.hasActiveMedia) {
        [dlna playWithCompletion:^(NSError *error) {
            if (error) {
                [dlna castSong:song kind:dlna.currentKind completion:nil];
            }
        }];
    } else {
        [dlna castSong:song kind:dlna.currentKind completion:nil];
    }
}

#pragma mark - Refresh

- (NSString *)stateTextForManager:(DLNAManager *)dlna {
    NSString *device = dlna.currentDevice.displayName ?: @"未选择设备";
    switch (dlna.playbackState) {
        case DLNAPlaybackStateIdle:
            return [NSString stringWithFormat:@"未投屏 · %@", device];
        case DLNAPlaybackStateTransitioning:
            return [NSString stringWithFormat:@"正在缓冲… · %@", device];
        case DLNAPlaybackStatePlaying:
            return [NSString stringWithFormat:@"正在播放 · %@ · %@", [Song kindFolderName:dlna.currentKind], device];
        case DLNAPlaybackStatePaused:
            return [NSString stringWithFormat:@"已暂停 · %@", device];
        case DLNAPlaybackStateStopped:
            return [NSString stringWithFormat:@"已停止 · %@", device];
        case DLNAPlaybackStateError:
            return dlna.lastErrorMessage.length > 0 ? [NSString stringWithFormat:@"投屏出错：%@", dlna.lastErrorMessage] : @"投屏出错";
    }
    return @"";
}

- (void)refresh {
    DLNAManager *dlna = [DLNAManager sharedManager];
    Song *song = dlna.currentSong;
    self.currentSong = song;
    self.hidden = (song == nil);
    if (!song) {
        return;
    }
    self.titleLabel.text = [NSString stringWithFormat:@"%@ - %@", song.displayTitle, song.displayArtist];
    self.stateLabel.text = [self stateTextForManager:dlna];
    self.playButton.hidden = (dlna.playbackState == DLNAPlaybackStateTransitioning);
    self.playButton.titleLabel.font = [UIFont systemFontOfSize:22.0];
    [self.playButton setTitle:(dlna.playbackState == DLNAPlaybackStatePlaying ? @"⏸" : @"▶") forState:UIControlStateNormal];

    if (self.currentSongId != song.songId) {
        self.currentSongId = song.songId;
        self.coverView.image = nil;
        __weak typeof(self) weakSelf = self;
        [[CoverLoader sharedLoader] loadCoverForSong:song completion:^(UIImage *image) {
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || strongSelf.currentSongId != song.songId) {
                return;
            }
            strongSelf.coverView.image = image;
        }];
    }
}

@end
