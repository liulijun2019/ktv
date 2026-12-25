//
//  LyricsView.m
//  KaraokeCast
//

#import "LyricsView.h"
#include <math.h>

static const CGFloat kLinePadding = 12.0;

@interface LyricsView ()
@property (nonatomic, strong) NSArray<LyricLine *> *lines;
@property (nonatomic, assign) NSInteger currentIndex;   // -1：尚未到第一句
@property (nonatomic, copy) NSString *placeholderText;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *lineHeights;
@property (nonatomic, assign) CGFloat measuredWidth;
@end

@implementation LyricsView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _horizontalInset = 40.0;
        _lines = @[];
        _currentIndex = -1;
        _lineHeights = [NSMutableArray array];
        self.backgroundColor = [UIColor clearColor];
        self.contentMode = UIViewContentModeRedraw;
        self.userInteractionEnabled = NO;
    }
    return self;
}

- (UIFont *)currentFont {
    return [UIFont boldSystemFontOfSize:30.0];
}

- (UIFont *)normalFont {
    return [UIFont systemFontOfSize:21.0];
}

- (NSMutableParagraphStyle *)paragraphStyle {
    NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
    style.alignment = NSTextAlignmentCenter;
    style.lineSpacing = 6.0;
    style.lineBreakMode = NSLineBreakByWordWrapping;
    return style;
}

- (void)setHorizontalInset:(CGFloat)horizontalInset {
    if (_horizontalInset != horizontalInset) {
        _horizontalInset = horizontalInset;
        [self recomputeHeights];
        [self setNeedsDisplay];
    }
}

#pragma mark - Public

- (void)setLines:(NSArray<LyricLine *> *)lines {
    self.lines = lines ?: @[];
    self.currentIndex = -1;
    [self recomputeHeights];
    [self setNeedsDisplay];
}

- (void)setPlaceholderText:(NSString *)text {
    self.placeholderText = text ?: @"";
    [self setNeedsDisplay];
}

- (void)updateWithTime:(NSTimeInterval)time {
    NSInteger index = [self indexForTime:time];
    if (index != self.currentIndex) {
        self.currentIndex = index;
        [self setNeedsDisplay];
    }
}

#pragma mark - Layout

- (void)layoutSubviews {
    [super layoutSubviews];
    if (fabs(self.bounds.size.width - self.measuredWidth) > 1.0) {
        [self recomputeHeights];
        [self setNeedsDisplay];
    }
}

- (void)recomputeHeights {
    self.measuredWidth = self.bounds.size.width;
    [self.lineHeights removeAllObjects];
    CGFloat textWidth = MAX(self.bounds.size.width - self.horizontalInset * 2.0, 40.0);
    NSMutableParagraphStyle *style = [self paragraphStyle];
    for (NSUInteger i = 0; i < self.lines.count; i++) {
        UIFont *font = [self normalFont];
        NSDictionary *attrs = @{NSFontAttributeName: font, NSParagraphStyleAttributeName: style};
        NSString *text = self.lines[i].text ?: @"";
        CGRect rect = [text boundingRectWithSize:CGSizeMake(textWidth, CGFLOAT_MAX)
                                         options:NSStringDrawingUsesLineFragmentOrigin
                                      attributes:attrs
                                         context:nil];
        CGFloat height = ceil(rect.size.height) + kLinePadding * 2.0 + 8.0;
        [self.lineHeights addObject:@(height)];
    }
}

- (CGFloat)heightForLine:(NSUInteger)index isCurrent:(BOOL)isCurrent {
    if (index < self.lineHeights.count) {
        return [self.lineHeights[index] doubleValue];
    }
    return isCurrent ? 80.0 : 56.0;
}

- (NSInteger)indexForTime:(NSTimeInterval)time {
    NSArray<LyricLine *> *lines = self.lines;
    if (lines.count == 0) {
        return -1;
    }
    if (time < lines[0].time) {
        return -1;
    }
    NSInteger low = 0;
    NSInteger high = (NSInteger)lines.count - 1;
    NSInteger answer = -1;
    while (low <= high) {
        NSInteger mid = low + (high - low) / 2;
        if (lines[(NSUInteger)mid].time <= time) {
            answer = mid;
            low = mid + 1;
        } else {
            high = mid - 1;
        }
    }
    return answer;
}

#pragma mark - Drawing

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) {
        return;
    }
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height;
    if (width <= 0 || height <= 0) {
        return;
    }

    if (self.lines.count == 0) {
        NSString *placeholder = self.placeholderText.length > 0 ? self.placeholderText : @"暂无歌词";
        NSMutableParagraphStyle *style = [self paragraphStyle];
        NSDictionary *attrs = @{
                                NSFontAttributeName: [UIFont systemFontOfSize:22.0],
                                NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.45],
                                NSParagraphStyleAttributeName: style,
                                };
        CGRect textRect = [placeholder boundingRectWithSize:CGSizeMake(width - 80.0, CGFLOAT_MAX)
                                                    options:NSStringDrawingUsesLineFragmentOrigin
                                                 attributes:attrs
                                                    context:nil];
        CGRect drawRect = CGRectMake(40.0, (height - textRect.size.height) / 2.0, width - 80.0, textRect.size.height);
        [placeholder drawWithRect:drawRect options:NSStringDrawingUsesLineFragmentOrigin attributes:attrs context:nil];
        return;
    }

    if (fabs(width - self.measuredWidth) > 1.0 || self.lineHeights.count != self.lines.count) {
        [self recomputeHeights];
    }

    NSInteger idx = self.currentIndex;
    NSInteger anchor = idx >= 0 ? idx : 0; // 还没到第一句时把第一句放在中间
    NSInteger count = (NSInteger)self.lines.count;
    if (anchor >= count) {
        anchor = count - 1;
    }
    CGFloat textWidth = MAX(width - self.horizontalInset * 2.0, 40.0);
    NSMutableParagraphStyle *style = [self paragraphStyle];

    // 当前行垂直居中
    CGFloat anchorHeight = [self heightForLine:(NSUInteger)anchor isCurrent:(idx == anchor)];
    CGFloat anchorY = height / 2.0 - anchorHeight / 2.0;

    // 向上绘制
    CGFloat y = anchorY;
    for (NSInteger i = anchor - 1; i >= 0; i--) {
        CGFloat h = [self heightForLine:(NSUInteger)i isCurrent:(idx == i)];
        y -= h;
        if (y < -h) {
            break;
        }
        [self drawLineAtIndex:i y:y height:h textWidth:textWidth style:style isCurrent:(idx == i)];
    }
    // 当前行
    [self drawLineAtIndex:anchor y:anchorY height:anchorHeight textWidth:textWidth style:style isCurrent:(idx == anchor)];
    // 向下绘制
    y = anchorY + anchorHeight;
    for (NSInteger i = anchor + 1; i < count; i++) {
        if (y > height + 40.0) {
            break;
        }
        CGFloat h = [self heightForLine:(NSUInteger)i isCurrent:(idx == i)];
        [self drawLineAtIndex:i y:y height:h textWidth:textWidth style:style isCurrent:(idx == i)];
        y += h;
    }
}

- (void)drawLineAtIndex:(NSInteger)index y:(CGFloat)y height:(CGFloat)height textWidth:(CGFloat)textWidth style:(NSParagraphStyle *)style isCurrent:(BOOL)isCurrent {
    if (index < 0 || index >= (NSInteger)self.lines.count) {
        return;
    }
    NSString *text = self.lines[(NSUInteger)index].text ?: @"";
    UIFont *font = isCurrent ? [self currentFont] : [self normalFont];
    UIColor *color = isCurrent
        ? [UIColor colorWithRed:1.0 green:0.86 blue:0.35 alpha:1.0]
        : [UIColor colorWithWhite:1.0 alpha:0.5];
    NSDictionary *attrs = @{
                            NSFontAttributeName: font,
                            NSForegroundColorAttributeName: color,
                            NSParagraphStyleAttributeName: style,
                            };
    CGRect drawRect = CGRectMake(self.horizontalInset, y + kLinePadding, textWidth, height - kLinePadding * 2.0);
    [text drawWithRect:drawRect options:NSStringDrawingUsesLineFragmentOrigin attributes:attrs context:nil];
}

@end
