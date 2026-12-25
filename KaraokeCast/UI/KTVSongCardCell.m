//
//  KTVSongCardCell.m
//  KaraokeCast
//

#import "KTVSongCardCell.h"
#import "CoverLoader.h"
#import "NetworkUtils.h"

static const CGFloat kCardHeight = 256.0;

@interface KTVSongCardCell ()
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *placeholderLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UILabel *vocalTag;
@property (nonatomic, strong) UILabel *instTag;
@property (nonatomic, strong) UILabel *lyricTag;
@property (nonatomic, strong) UIButton *actionButton;
@property (nonatomic, assign) NSInteger currentSongId;
@end

@implementation KTVSongCardCell

+ (CGFloat)cardHeight {
    return kCardHeight;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.contentView.backgroundColor = [UIColor whiteColor];
        self.contentView.layer.cornerRadius = 12.0;
        self.contentView.layer.borderWidth = 1.0;
        self.contentView.layer.borderColor = [UIColor colorWithRed:0.89 green:0.90 blue:0.94 alpha:1.0].CGColor;
        self.contentView.clipsToBounds = YES;

        _coverView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 8.0;
        _coverView.backgroundColor = [UIColor colorWithRed:0.93 green:0.94 blue:0.97 alpha:1.0];
        _coverView.userInteractionEnabled = NO;
        [self.contentView addSubview:_coverView];

        _placeholderLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _placeholderLabel.text = @"♪";
        _placeholderLabel.font = [UIFont systemFontOfSize:40.0];
        _placeholderLabel.textColor = [UIColor colorWithWhite:0.62 alpha:1.0];
        _placeholderLabel.textAlignment = NSTextAlignmentCenter;
        [_coverView addSubview:_placeholderLabel];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [UIFont boldSystemFontOfSize:17.0];
        _titleLabel.textColor = [UIColor colorWithRed:0.13 green:0.14 blue:0.20 alpha:1.0];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_titleLabel];

        _artistLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _artistLabel.font = [UIFont systemFontOfSize:13.0];
        _artistLabel.textColor = [UIColor colorWithRed:0.45 green:0.47 blue:0.55 alpha:1.0];
        _artistLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_artistLabel];

        _vocalTag = [self makeTagLabel];
        _instTag = [self makeTagLabel];
        _lyricTag = [self makeTagLabel];
        [self.contentView addSubview:_vocalTag];
        [self.contentView addSubview:_instTag];
        [self.contentView addSubview:_lyricTag];

        _actionButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _actionButton.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
        _actionButton.layer.cornerRadius = 8.0;
        [_actionButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [_actionButton addTarget:self action:@selector(actionTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_actionButton];

        UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPressed:)];
        longPress.minimumPressDuration = 0.6;
        [self.contentView addGestureRecognizer:longPress];
    }
    return self;
}

- (UILabel *)makeTagLabel {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.font = [UIFont boldSystemFontOfSize:11.0];
    label.textAlignment = NSTextAlignmentCenter;
    label.layer.cornerRadius = 4.0;
    label.clipsToBounds = YES;
    return label;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat h = self.contentView.bounds.size.height;
    self.coverView.frame = CGRectMake(8.0, 8.0, w - 16.0, 128.0);
    self.placeholderLabel.frame = self.coverView.bounds;
    self.titleLabel.frame = CGRectMake(10.0, 143.0, w - 20.0, 22.0);
    self.artistLabel.frame = CGRectMake(10.0, 167.0, w - 20.0, 17.0);

    CGFloat x = 10.0;
    CGFloat tagY = 189.0;
    for (UILabel *tag in @[self.vocalTag, self.instTag, self.lyricTag]) {
        if (tag.hidden) {
            continue;
        }
        CGSize size = [tag sizeThatFits:CGSizeMake(200.0, 20.0)];
        CGFloat tagWidth = ceil(size.width) + 14.0;
        tag.frame = CGRectMake(x, tagY, tagWidth, 20.0);
        x += tagWidth + 5.0;
    }

    self.actionButton.frame = CGRectMake(10.0, h - 40.0, w - 20.0, 32.0);
}

- (void)setTag:(UILabel *)tag text:(NSString *)text active:(BOOL)active color:(UIColor *)color {
    tag.hidden = NO;
    tag.text = text;
    if (active) {
        tag.backgroundColor = [color colorWithAlphaComponent:0.14];
        tag.textColor = color;
    } else {
        tag.backgroundColor = [UIColor colorWithRed:0.94 green:0.945 blue:0.965 alpha:1.0];
        tag.textColor = [UIColor colorWithWhite:0.68 alpha:1.0];
    }
    [tag setNeedsLayout];
}

- (void)setButtonTitle:(NSString *)title enabled:(BOOL)enabled color:(UIColor *)color {
    [self.actionButton setTitle:title forState:UIControlStateNormal];
    self.actionButton.enabled = enabled;
    self.actionButton.backgroundColor = enabled ? color : [UIColor colorWithRed:0.90 green:0.91 blue:0.94 alpha:1.0];
    [self.actionButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.actionButton setTitleColor:[UIColor colorWithWhite:0.55 alpha:1.0] forState:UIControlStateDisabled];
}

- (void)configureWithSong:(Song *)song corrupt:(BOOL)corrupt {
    self.currentSongId = song.songId;
    self.titleLabel.text = song.displayTitle;
    NSString *durationText = song.duration > 0 ? [NetworkUtils formatDuration:song.duration] : @"--:--";
    if (corrupt) {
        self.artistLabel.text = [NSString stringWithFormat:@"%@ · 文件损坏，长按可删除", song.displayArtist];
        self.artistLabel.textColor = [UIColor redColor];
    } else {
        self.artistLabel.text = [NSString stringWithFormat:@"%@ · %@", song.displayArtist, durationText];
        self.artistLabel.textColor = [UIColor colorWithRed:0.45 green:0.47 blue:0.55 alpha:1.0];
    }

    UIColor *green = [UIColor colorWithRed:0.12 green:0.60 blue:0.36 alpha:1.0];
    UIColor *orange = [UIColor colorWithRed:0.93 green:0.45 blue:0.10 alpha:1.0];
    UIColor *purple = [UIColor colorWithRed:0.42 green:0.27 blue:0.85 alpha:1.0];
    [self setTag:self.vocalTag text:@"原唱" active:song.hasVocal color:green];
    [self setTag:self.instTag text:@"伴唱" active:song.hasInst color:orange];
    [self setTag:self.lyricTag text:@"歌词" active:song.hasLyrics color:purple];

    if (!song.hasVocal) {
        [self setButtonTitle:@"下载原唱视频" enabled:YES color:orange];
    } else if (!song.hasInst) {
        [self setButtonTitle:@"下载伴唱视频" enabled:YES color:orange];
    } else {
        [self setButtonTitle:@"投屏点歌" enabled:YES color:purple];
    }
    [self setNeedsLayout];

    self.coverView.image = nil;
    self.placeholderLabel.hidden = NO;
    NSInteger songId = song.songId;
    __weak typeof(self) weakSelf = self;
    [[CoverLoader sharedLoader] loadCoverForSong:song completion:^(UIImage *image) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.currentSongId != songId) {
            return;
        }
        if (image) {
            strongSelf.coverView.image = image;
            strongSelf.placeholderLabel.hidden = YES;
        }
    }];
}

- (void)actionTapped {
    if (self.onActionTap) {
        self.onActionTap();
    }
}

- (void)longPressed:(UILongPressGestureRecognizer *)recognizer {
    if (recognizer.state == UIGestureRecognizerStateBegan && self.onDeleteRequest) {
        self.onDeleteRequest();
    }
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.currentSongId = 0;
    self.coverView.image = nil;
    self.placeholderLabel.hidden = NO;
    self.onActionTap = nil;
    self.onDeleteRequest = nil;
}

@end
