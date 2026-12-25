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
        _titleLabel.textColor = [UIColor colorWithWhite:0.90 alpha:1.0];
        _titleLabel.numberOfLines = 1;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_titleLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.titleLabel.frame = CGRectMake(6.0, self.bounds.size.height - 28.0, self.bounds.size.width - 12.0, 22.0);
}

@end
