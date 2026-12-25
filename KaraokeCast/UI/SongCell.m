//
//  SongCell.m
//  KaraokeCast
//

#import "SongCell.h"
#import "CacheManager.h"
#import "CoverLoader.h"
#import "NetworkUtils.h"

@interface SongCell ()
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) UILabel *placeholderLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *tagsLabel;
@property (nonatomic, assign) NSInteger currentSongId;
@end

@implementation SongCell

+ (CGFloat)cellHeight {
    return 78.0;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.accessoryType = UITableViewCellAccessoryNone;

        _coverView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 6.0;
        _coverView.backgroundColor = [UIColor colorWithWhite:0.9 alpha:1.0];
        [self.contentView addSubview:_coverView];

        _placeholderLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _placeholderLabel.text = @"♪";
        _placeholderLabel.font = [UIFont systemFontOfSize:26.0];
        _placeholderLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
        _placeholderLabel.textAlignment = NSTextAlignmentCenter;
        [_coverView addSubview:_placeholderLabel];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [UIFont boldSystemFontOfSize:17.0];
        _titleLabel.textColor = [UIColor blackColor];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _subtitleLabel.font = [UIFont systemFontOfSize:13.0];
        _subtitleLabel.textColor = [UIColor darkGrayColor];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_subtitleLabel];

        _tagsLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _tagsLabel.font = [UIFont systemFontOfSize:13.0];
        _tagsLabel.textColor = [UIColor colorWithRed:0.85 green:0.35 blue:0.05 alpha:1.0];
        _tagsLabel.textAlignment = NSTextAlignmentRight;
        _tagsLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_tagsLabel];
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

    CGFloat tagsWidth = 150.0;
    CGFloat textX = 16.0 + coverSide + 12.0;
    self.tagsLabel.frame = CGRectMake(w - tagsWidth - 16.0, 10.0, tagsWidth, 20.0);
    CGFloat titleWidth = self.tagsLabel.frame.origin.x - textX - 8.0;
    self.titleLabel.frame = CGRectMake(textX, 10.0, titleWidth, 24.0);
    self.subtitleLabel.frame = CGRectMake(textX, 36.0, w - textX - 16.0, 18.0);
    self.tagsLabel.frame = CGRectMake(w - tagsWidth - 16.0, 11.0, tagsWidth, 20.0);
}

- (void)configureWithSong:(Song *)song {
    self.currentSongId = song.songId;
    self.titleLabel.text = song.displayTitle;

    NSString *durationText = song.duration > 0 ? [NetworkUtils formatDuration:song.duration] : @"--:--";
    BOOL corrupted = [[CacheManager sharedManager] isSongCorrupted:song.songId];
    if (corrupted) {
        self.subtitleLabel.text = [NSString stringWithFormat:@"%@ · %@ · 文件损坏，请重新下载或删除", song.displayArtist, durationText];
        self.subtitleLabel.textColor = [UIColor redColor];
    } else {
        self.subtitleLabel.text = [NSString stringWithFormat:@"%@ · %@", song.displayArtist, durationText];
        self.subtitleLabel.textColor = [UIColor darkGrayColor];
    }

    NSMutableArray *tags = [NSMutableArray array];
    if (song.hasVocal) [tags addObject:@"原唱"];
    if (song.hasInst) [tags addObject:@"伴奏"];
    if (song.hasLyrics) [tags addObject:@"歌词"];
    if (song.source.length > 0 && [song.source isEqualToString:SongSourceOnline]) {
        [tags addObject:@"在线"];
    }
    self.tagsLabel.text = [tags componentsJoinedByString:@" "];
    self.tagsLabel.textColor = corrupted ? [UIColor redColor] : [UIColor colorWithRed:0.85 green:0.35 blue:0.05 alpha:1.0];

    self.coverView.image = nil;
    self.placeholderLabel.hidden = NO;
    NSInteger songId = song.songId;
    __weak typeof(self) weakSelf = self;
    [[CoverLoader sharedLoader] loadCoverForSong:song completion:^(UIImage *image) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf || strongSelf.currentSongId != songId) {
            return;
        }
        strongSelf.coverView.image = image;
        strongSelf.placeholderLabel.hidden = (image != nil);
    }];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.currentSongId = 0;
    self.coverView.image = nil;
    self.placeholderLabel.hidden = NO;
}

@end
