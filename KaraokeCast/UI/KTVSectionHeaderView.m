//
//  KTVSectionHeaderView.m
//  KaraokeCast
//

#import "KTVSectionHeaderView.h"

@interface KTVSectionHeaderView ()
@property (nonatomic, strong, readwrite) UILabel *titleLabel;
@end

@implementation KTVSectionHeaderView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
        _titleLabel.textColor = [UIColor colorWithRed:0.25 green:0.27 blue:0.35 alpha:1.0];
        _titleLabel.numberOfLines = 1;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_titleLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.titleLabel.frame = CGRectMake(4.0, self.bounds.size.height - 28.0, self.bounds.size.width - 8.0, 22.0);
}

@end
