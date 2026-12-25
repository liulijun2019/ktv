//
//  OnlineSongCell.m
//  KaraokeCast
//

#import "OnlineSongCell.h"
#import "CoverLoader.h"
#import "NetworkUtils.h"

@interface OnlineSongCell ()
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *placeholderLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *tagLabel;
@property (nonatomic, strong) UIButton *downloadButton;
@property (nonatomic, copy) NSString *currentKey;
@end

@implementation OnlineSongCell

+ (CGFloat)cellHeight {
    return 84.0;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];

        _coverView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 6.0;
        _coverView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
        [self.contentView addSubview:_coverView];

        _placeholderLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _placeholderLabel.text = @"♪";
        _placeholderLabel.font = [UIFont systemFontOfSize:26.0];
        _placeholderLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
        _placeholderLabel.textAlignment = NSTextAlignmentCenter;
        [_coverView addSubview:_placeholderLabel];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [UIFont boldSystemFontOfSize:17.0];
        _titleLabel.textColor = [UIColor colorWithWhite:0.95 alpha:1.0];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _subtitleLabel.font = [UIFont systemFontOfSize:13.0];
        _subtitleLabel.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_subtitleLabel];

        _tagLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _tagLabel.font = [UIFont systemFontOfSize:12.0];
        _tagLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_tagLabel];

        _downloadButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _downloadButton.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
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
    CGFloat coverSide = 56.0;
    self.coverView.frame = CGRectMake(16.0, (h - coverSide) / 2.0, coverSide, coverSide);
    self.placeholderLabel.frame = self.coverView.bounds;

    self.downloadButton.frame = CGRectMake(w - 96.0, (h - 36.0) / 2.0, 80.0, 36.0);
    CGFloat textX = 16.0 + coverSide + 12.0;
    CGFloat textW = self.downloadButton.frame.origin.x - textX - 8.0;
    self.titleLabel.frame = CGRectMake(textX, 8.0, textW, 24.0);
    self.subtitleLabel.frame = CGRectMake(textX, 32.0, textW, 18.0);
    self.tagLabel.frame = CGRectMake(textX, 54.0, textW, 18.0);
}

- (void)downloadTapped {
    if (self.onDownloadTap) {
        self.onDownloadTap();
    }
}

- (void)setButtonTitle:(NSString *)title enabled:(BOOL)enabled color:(UIColor *)color solid:(BOOL)solid {
    [self.downloadButton setTitle:title forState:UIControlStateNormal];
    self.downloadButton.enabled = enabled;
    if (solid) {
        self.downloadButton.backgroundColor = enabled ? color : [UIColor colorWithWhite:1.0 alpha:0.09];
        [self.downloadButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [self.downloadButton setTitleColor:[UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0] forState:UIControlStateDisabled];
        self.downloadButton.layer.borderColor = [UIColor clearColor].CGColor;
    } else {
        self.downloadButton.backgroundColor = [UIColor clearColor];
        [self.downloadButton setTitleColor:color forState:UIControlStateNormal];
        self.downloadButton.layer.borderColor = color.CGColor;
    }
}

- (void)configureWithSong:(OnlineSong *)song downloadItem:(DownloadItem *)item alreadyInLibrary:(BOOL)alreadyInLibrary {
    self.currentKey = [song uniqueKey];
    self.titleLabel.text = song.title.length > 0 ? song.title : @"未知歌曲";

    NSMutableArray *subtitleParts = [NSMutableArray array];
    if (song.artist.length > 0) [subtitleParts addObject:song.artist];
    if (song.album.length > 0) [subtitleParts addObject:song.album];
    if (song.duration > 0) [subtitleParts addObject:[NetworkUtils formatDuration:song.duration]];
    self.subtitleLabel.text = [subtitleParts componentsJoinedByString:@" · "];

    BOOL accompaniment = [song isAccompaniment];
    self.tagLabel.text = [NSString stringWithFormat:@"%@ · %@", song.isVideo ? @"视频" : @"音频", accompaniment ? @"伴奏（下载到 inst/）" : @"原唱（下载到 vocal/）"];
    if (song.isVideo) {
        self.tagLabel.textColor = accompaniment
            ? [UIColor colorWithRed:0.75 green:0.2 blue:0.55 alpha:1.0]
            : [UIColor colorWithRed:0.15 green:0.4 blue:0.8 alpha:1.0];
    } else {
        self.tagLabel.textColor = accompaniment
            ? [UIColor colorWithRed:0.85 green:0.35 blue:0.05 alpha:1.0]
            : [UIColor colorWithRed:0.1 green:0.55 blue:0.35 alpha:1.0];
    }

    UIColor *tint = self.tintColor ?: [UIColor colorWithRed:0.0 green:0.48 blue:1.0 alpha:1.0];
    BOOL completed = alreadyInLibrary || (item && item.status == DownloadItemStatusCompleted);
    if (completed) {
        [self setButtonTitle:@"✓ 已下载" enabled:NO color:[UIColor colorWithRed:0.1 green:0.55 blue:0.35 alpha:1.0] solid:NO];
    } else if (item && (item.status == DownloadItemStatusQueued || item.status == DownloadItemStatusDownloading)) {
        [self setButtonTitle:@"下载中" enabled:NO color:[UIColor grayColor] solid:YES];
    } else if (item && item.status == DownloadItemStatusPaused) {
        [self setButtonTitle:@"继续" enabled:YES color:[UIColor colorWithRed:0.85 green:0.45 blue:0.05 alpha:1.0] solid:YES];
    } else if (item && item.status == DownloadItemStatusFailed) {
        [self setButtonTitle:@"重试" enabled:YES color:[UIColor colorWithRed:0.8 green:0.2 blue:0.2 alpha:1.0] solid:YES];
    } else {
        [self setButtonTitle:@"下载" enabled:YES color:tint solid:YES];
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

- (void)prepareForReuse {
    [super prepareForReuse];
    self.currentKey = nil;
    self.coverView.image = nil;
    self.placeholderLabel.hidden = NO;
    self.onDownloadTap = nil;
}

@end
