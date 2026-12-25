//
//  DownloadCell.m
//  KaraokeCast
//

#import "DownloadCell.h"
#import "NetworkUtils.h"

@interface DownloadCell ()
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *actionButton;
@end

@implementation DownloadCell

+ (CGFloat)cellHeight {
    return 98.0;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.backgroundColor = [UIColor clearColor];
        self.contentView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [UIFont boldSystemFontOfSize:16.0];
        _titleLabel.textColor = [UIColor colorWithWhite:0.95 alpha:1.0];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _subtitleLabel.font = [UIFont systemFontOfSize:12.0];
        _subtitleLabel.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_subtitleLabel];

        _progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
        _progressView.progressTintColor = [UIColor colorWithRed:0.545 green:0.424 blue:1.0 alpha:1.0];
        [self.contentView addSubview:_progressView];

        _statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _statusLabel.font = [UIFont systemFontOfSize:12.0];
        _statusLabel.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
        _statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:_statusLabel];

        _actionButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _actionButton.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
        _actionButton.layer.cornerRadius = 8.0;
        _actionButton.layer.borderWidth = 1.0;
        [_actionButton addTarget:self action:@selector(actionTapped) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_actionButton];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.contentView.bounds.size.width;
    self.actionButton.frame = CGRectMake(w - 92.0, 28.0, 76.0, 36.0);
    CGFloat textW = self.actionButton.frame.origin.x - 16.0 - 8.0;
    self.titleLabel.frame = CGRectMake(16.0, 10.0, textW, 22.0);
    self.subtitleLabel.frame = CGRectMake(16.0, 33.0, textW, 16.0);
    self.progressView.frame = CGRectMake(16.0, 58.0, w - 32.0, 4.0);
    self.statusLabel.frame = CGRectMake(16.0, 70.0, w - 32.0, 18.0);
}

- (void)actionTapped {
    if (self.onActionTap) {
        self.onActionTap();
    }
}

- (void)configureWithItem:(DownloadItem *)item {
    self.titleLabel.text = [NSString stringWithFormat:@"%@ - %@", item.song.title.length > 0 ? item.song.title : @"未知歌曲", item.song.artist.length > 0 ? item.song.artist : @"未知歌手"];
    self.subtitleLabel.text = [NSString stringWithFormat:@"%@ · 来源：%@ · %@", item.kindDisplayName, item.source.name.length > 0 ? item.source.name : @"未知源", item.statusText];
    self.progressView.progress = (float)item.progress;

    switch (item.status) {
        case DownloadItemStatusQueued: {
            self.statusLabel.text = @"排队中（最多同时下载 2 个任务）";
            self.statusLabel.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
            [self setActionTitle:@"暂停" color:[UIColor colorWithRed:0.85 green:0.45 blue:0.05 alpha:1.0] hidden:NO];
            break;
        }
        case DownloadItemStatusDownloading: {
            NSString *detail = item.totalBytesExpected > 0
                ? [NSString stringWithFormat:@"%@ / %@", [NetworkUtils formatBytes:item.totalBytesWritten], [NetworkUtils formatBytes:item.totalBytesExpected]]
                : [NetworkUtils formatBytes:item.totalBytesWritten];
            self.statusLabel.text = [NSString stringWithFormat:@"下载中 … %@", detail];
            self.statusLabel.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
            [self setActionTitle:@"暂停" color:[UIColor colorWithRed:0.85 green:0.45 blue:0.05 alpha:1.0] hidden:NO];
            break;
        }
        case DownloadItemStatusPaused: {
            self.statusLabel.text = item.hasResumeData ? @"已暂停（点「继续」断点续传）" : @"已暂停（点「继续」重新下载）";
            self.statusLabel.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
            [self setActionTitle:@"继续" color:[UIColor colorWithRed:0.0 green:0.48 blue:1.0 alpha:1.0] hidden:NO];
            break;
        }
        case DownloadItemStatusCompleted: {
            NSString *saved = item.destRelativePath.length > 0 ? [NSString stringWithFormat:@"已保存到 Documents/%@", item.destRelativePath] : @"已完成并入库";
            self.statusLabel.text = saved;
            self.statusLabel.textColor = [UIColor colorWithRed:0.1 green:0.55 blue:0.35 alpha:1.0];
            [self setActionTitle:@"✓" color:[UIColor colorWithRed:0.1 green:0.55 blue:0.35 alpha:1.0] hidden:YES];
            break;
        }
        case DownloadItemStatusFailed: {
            self.statusLabel.text = item.statusText;
            self.statusLabel.textColor = [UIColor redColor];
            [self setActionTitle:@"重试" color:[UIColor colorWithRed:0.8 green:0.2 blue:0.2 alpha:1.0] hidden:NO];
            break;
        }
    }
}

- (void)setActionTitle:(NSString *)title color:(UIColor *)color hidden:(BOOL)hidden {
    self.actionButton.hidden = hidden;
    [self.actionButton setTitle:title forState:UIControlStateNormal];
    [self.actionButton setTitleColor:color forState:UIControlStateNormal];
    self.actionButton.layer.borderColor = color.CGColor;
    self.actionButton.backgroundColor = [UIColor clearColor];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.onActionTap = nil;
}

@end
