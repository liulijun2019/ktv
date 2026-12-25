//
//  KTVOnlineCardCell.m
//  KaraokeCast
//

#import "KTVOnlineCardCell.h"
#import "CoverLoader.h"
#import "NetworkUtils.h"

static const CGFloat kOnlineCardHeight = 236.0;

@interface KTVOnlineCardCell ()
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *placeholderLabel;
@property (nonatomic, strong) UILabel *mvBadge;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *tagLabel;
@property (nonatomic, strong) UIButton *downloadButton;
@property (nonatomic, copy) NSString *currentKey;
@end

@implementation KTVOnlineCardCell

+ (CGFloat)cardHeight {
    return kOnlineCardHeight;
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
        _placeholderLabel.font = [UIFont systemFontOfSize:36.0];
        _placeholderLabel.textColor = [UIColor colorWithWhite:0.62 alpha:1.0];
        _placeholderLabel.textAlignment = NSTextAlignmentCenter;
        [_coverView addSubview:_placeholderLabel];

        _mvBadge = [[UILabel alloc] initWithFrame:CGRectZero];
        _mvBadge.text = @" MV ";
        _mvBadge.font = [UIFont boldSystemFontOfSize:11.0];
        _mvBadge.textColor = [UIColor whiteColor];
        _mvBadge.backgroundColor = [UIColor colorWithRed:0.16 green:0.42 blue:0.86 alpha:0.92];
        _mvBadge.layer.cornerRadius = 4.0;
        _mvBadge.clipsToBounds = YES;
        _mvBadge.textAlignment = NSTextAlignmentCenter;
        [_coverView addSubview:_mvBadge];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [UIFont boldSystemFontOfSize:16.0];
        _titleLabel.textColor = [UIColor colorWithRed:0.13 green:0.14 blue:0.20 alpha:1.0];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _subtitleLabel.font = [UIFont systemFontOfSize:13.0];
        _subtitleLabel.textColor = [UIColor colorWithRed:0.45 green:0.47 blue:0.55 alpha:1.0];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_subtitleLabel];

        _tagLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _tagLabel.font = [UIFont systemFontOfSize:12.0];
        _tagLabel.textColor = [UIColor colorWithRed:0.16 green:0.42 blue:0.86 alpha:1.0];
        _tagLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_tagLabel];

        _downloadButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _downloadButton.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
        _downloadButton.layer.cornerRadius = 8.0;
        _downloadButton.layer.borderWidth = 1.0;
        [_downloadButton addTarget:self action:@selector(downloadTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_downloadButton];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat h = self.contentView.bounds.size.height;
    self.coverView.frame = CGRectMake(8.0, 8.0, w - 16.0, 112.0);
    self.placeholderLabel.frame = self.coverView.bounds;
    self.mvBadge.frame = CGRectMake(12.0, 12.0, 34.0, 18.0);
    self.titleLabel.frame = CGRectMake(10.0, 127.0, w - 20.0, 22.0);
    self.subtitleLabel.frame = CGRectMake(10.0, 151.0, w - 20.0, 17.0);
    self.tagLabel.frame = CGRectMake(10.0, 171.0, w - 20.0, 18.0);
    self.downloadButton.frame = CGRectMake(10.0, h - 40.0, w - 20.0, 32.0);
}

- (void)setButtonTitle:(NSString *)title enabled:(BOOL)enabled color:(UIColor *)color solid:(BOOL)solid {
    [self.downloadButton setTitle:title forState:UIControlStateNormal];
    self.downloadButton.enabled = enabled;
    if (solid) {
        self.downloadButton.backgroundColor = enabled ? color : [UIColor colorWithRed:0.90 green:0.91 blue:0.94 alpha:1.0];
        [self.downloadButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [self.downloadButton setTitleColor:[UIColor colorWithWhite:0.55 alpha:1.0] forState:UIControlStateDisabled];
        self.downloadButton.layer.borderColor = (enabled ? color : [UIColor colorWithRed:0.88 green:0.89 blue:0.92 alpha:1.0]).CGColor;
    } else {
        self.downloadButton.backgroundColor = [UIColor clearColor];
        [self.downloadButton setTitleColor:color forState:UIControlStateNormal];
        self.downloadButton.layer.borderColor = color.CGColor;
    }
}

- (void)configureWithSong:(OnlineSong *)song state:(KTVOnlineCardState)state {
    self.currentKey = [song uniqueKey];
    self.titleLabel.text = song.title.length > 0 ? song.title : @"未知歌曲";

    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (song.artist.length > 0) [parts addObject:song.artist];
    if (song.duration > 0) [parts addObject:[NetworkUtils formatDuration:song.duration]];
    if (song.album.length > 0) [parts addObject:song.album];
    self.subtitleLabel.text = [parts componentsJoinedByString:@" · "];

    NSString *sourceName = song.sourceName.length > 0 ? song.sourceName : @"在线云曲库";
    self.tagLabel.text = [NSString stringWithFormat:@"视频 · %@ · 下载原唱+伴唱", sourceName];

    UIColor *orange = [UIColor colorWithRed:0.93 green:0.45 blue:0.10 alpha:1.0];
    UIColor *green = [UIColor colorWithRed:0.12 green:0.60 blue:0.36 alpha:1.0];
    if (state == KTVOnlineCardStateInLibrary) {
        [self setButtonTitle:@"✓ 已在曲库" enabled:NO color:green solid:NO];
    } else if (state == KTVOnlineCardStateDownloading) {
        [self setButtonTitle:@"正在下载 原唱+伴唱…" enabled:NO color:orange solid:YES];
    } else {
        [self setButtonTitle:@"下载 原唱+伴唱" enabled:YES color:orange solid:YES];
    }

    self.coverView.image = nil;
    self.placeholderLabel.hidden = NO;
    NSString *key = self.currentKey;
    NSString *coverURL = song.coverURL;
    __weak typeof(self) weakSelf = self;
    if (coverURL.length > 0) {
        [[CoverLoader sharedLoader] loadRemoteImageWithURL:coverURL completion:^(UIImage *image) {
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf || ![strongSelf.currentKey isEqualToString:key]) {
                return;
            }
            if (image) {
                strongSelf.coverView.image = image;
                strongSelf.placeholderLabel.hidden = YES;
            }
        }];
    }
}

- (void)downloadTapped {
    if (self.onDownloadTap) {
        self.onDownloadTap();
    }
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.currentKey = nil;
    self.coverView.image = nil;
    self.placeholderLabel.hidden = NO;
    self.onDownloadTap = nil;
}

@end
