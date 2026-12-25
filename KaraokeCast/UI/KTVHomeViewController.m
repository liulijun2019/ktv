//
//  KTVHomeViewController.m
//  KaraokeCast
//

#import "KTVHomeViewController.h"
#import "LibraryViewController.h"
#import "ArtistListViewController.h"
#import "LibraryScanner.h"
#import "DatabaseManager.h"
#import "CacheManager.h"
#import "KTVQueueManager.h"
#import "KTVControlBar.h"

#pragma mark - Tile view

@interface KTVTileView : UIView
@property (nonatomic, strong) CAGradientLayer *gradientLayer;
@property (nonatomic, strong) UILabel *glyphLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, copy) void (^onTap)(void);
@end

@implementation KTVTileView

- (instancetype)initWithTitle:(NSString *)title
                     subtitle:(NSString *)subtitle
                        glyph:(NSString *)glyph
                       colors:(NSArray<UIColor *> *)colors {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        self.layer.cornerRadius = 18.0;
        self.layer.borderWidth = 1.0;
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
        self.clipsToBounds = YES;
        self.backgroundColor = [UIColor colorWithWhite:0.15 alpha:1.0];

        _gradientLayer = [CAGradientLayer layer];
        NSMutableArray *cgColors = [NSMutableArray array];
        for (UIColor *color in colors) {
            [cgColors addObject:(id)color.CGColor];
        }
        _gradientLayer.colors = cgColors;
        _gradientLayer.startPoint = CGPointMake(0.0, 0.0);
        _gradientLayer.endPoint = CGPointMake(1.0, 1.0);
        [self.layer insertSublayer:_gradientLayer atIndex:0];

        _glyphLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _glyphLabel.text = glyph;
        _glyphLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.95];
        _glyphLabel.font = [UIFont systemFontOfSize:36.0];
        _glyphLabel.textAlignment = NSTextAlignmentLeft;
        _glyphLabel.adjustsFontSizeToFitWidth = YES;
        _glyphLabel.minimumScaleFactor = 0.5;
        [self addSubview:_glyphLabel];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.text = title;
        _titleLabel.font = [UIFont boldSystemFontOfSize:23.0];
        _titleLabel.textColor = [UIColor whiteColor];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _subtitleLabel.text = subtitle;
        _subtitleLabel.font = [UIFont systemFontOfSize:12.0];
        _subtitleLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.82];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_subtitleLabel];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)];
        [self addGestureRecognizer:tap];
    }
    return self;
}

- (void)tapped {
    self.alpha = 0.72;
    [UIView animateWithDuration:0.18 animations:^{
        self.alpha = 1.0;
    }];
    if (self.onTap) {
        self.onTap();
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.gradientLayer.frame = self.bounds;
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    BOOL tallCard = (h > 250.0 && h > w * 1.25);
    self.glyphLabel.font = [UIFont systemFontOfSize:(tallCard ? 66.0 : 34.0)];
    self.glyphLabel.frame = CGRectMake(16.0, tallCard ? 20.0 : 12.0, w - 32.0, tallCard ? 88.0 : 44.0);
    self.titleLabel.font = [UIFont boldSystemFontOfSize:(tallCard ? 30.0 : 22.0)];
    self.titleLabel.frame = CGRectMake(16.0, h - (tallCard ? 76.0 : 56.0), w - 32.0, tallCard ? 38.0 : 30.0);
    self.subtitleLabel.frame = CGRectMake(16.0, h - (tallCard ? 38.0 : 25.0), w - 32.0, 17.0);
}

@end

#pragma mark - Home view controller

@interface KTVHomeViewController ()
@property (nonatomic, strong) CAGradientLayer *bgLayer;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) NSArray<UIButton *> *topButtons;
@property (nonatomic, strong) NSArray<KTVTileView *> *tiles;
@property (nonatomic, strong) UILabel *queueBadge;
@property (nonatomic, copy) NSString *pendingArtist;
@property (nonatomic, assign) BOOL pendingPushLibrary;
@property (nonatomic, assign) BOOL scanning;
@end

@implementation KTVHomeViewController

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.edgesForExtendedLayout = UIRectEdgeNone;
    self.view.backgroundColor = [UIColor colorWithRed:0.03 green:0.07 blue:0.16 alpha:1.0];

    self.bgLayer = [CAGradientLayer layer];
    self.bgLayer.colors = @[(id)[UIColor colorWithRed:0.03 green:0.09 blue:0.20 alpha:1.0].CGColor,
                            (id)[UIColor colorWithRed:0.04 green:0.30 blue:0.36 alpha:1.0].CGColor,
                            (id)[UIColor colorWithRed:0.02 green:0.06 blue:0.14 alpha:1.0].CGColor];
    self.bgLayer.startPoint = CGPointMake(1.0, 0.0);
    self.bgLayer.endPoint = CGPointMake(0.0, 1.0);
    [self.view.layer insertSublayer:self.bgLayer atIndex:0];

    self.titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.titleLabel.text = @"KTV 点歌台";
    self.titleLabel.font = [UIFont boldSystemFontOfSize:25.0];
    self.titleLabel.textColor = [UIColor whiteColor];
    [self.view addSubview:self.titleLabel];

    self.subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.subtitleLabel.font = [UIFont systemFontOfSize:12.5];
    self.subtitleLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.72];
    self.subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.view addSubview:self.subtitleLabel];

    NSArray<NSArray<NSString *> *> *topSpecs = @[
        @[@"🔍", @"搜歌"],
        @[@"★", @"收藏"],
        @[@"↻", @"扫描"],
        @[@"⬇", @"下载"],
    ];
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    for (NSUInteger i = 0; i < topSpecs.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        NSString *title = [NSString stringWithFormat:@"%@\n%@", topSpecs[i][0], topSpecs[i][1]];
        [button setTitle:title forState:UIControlStateNormal];
        [button setTitleColor:[UIColor colorWithWhite:1.0 alpha:0.94] forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:11.0];
        button.titleLabel.numberOfLines = 2;
        button.titleLabel.textAlignment = NSTextAlignmentCenter;
        button.titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
        button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.09];
        button.layer.cornerRadius = 13.0;
        button.layer.borderWidth = 1.0;
        button.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.14].CGColor;
        button.tag = (NSInteger)i;
        [button addTarget:self action:@selector(topButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:button];
        [buttons addObject:button];
    }
    self.topButtons = buttons;

    [self buildTiles];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryDidChange:)
                                                 name:LibraryDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(queueDidChange:)
                                                 name:KTVQueueDidChangeNotification
                                               object:nil];
    [self updateSubtitle];
    [self updateQueueBadge];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIColor *)colorR:(CGFloat)r g:(CGFloat)g b:(CGFloat)b {
    return [UIColor colorWithRed:r green:g blue:b alpha:1.0];
}

- (void)addTileTitle:(NSString *)title
            subtitle:(NSString *)subtitle
               glyph:(NSString *)glyph
              colors:(NSArray<UIColor *> *)colors
                 col:(NSInteger)col
                 row:(NSInteger)row
             colSpan:(NSInteger)colSpan
             rowSpan:(NSInteger)rowSpan
              action:(NSString *)action {
    KTVTileView *tile = [[KTVTileView alloc] initWithTitle:title subtitle:subtitle glyph:glyph colors:colors];
    tile.tag = col | (row << 4) | (colSpan << 8) | (rowSpan << 12);
    __weak typeof(self) weakSelf = self;
    NSString *actionCopy = [action copy];
    tile.onTap = ^{
        [weakSelf handleTileAction:actionCopy];
    };
    [self.view addSubview:tile];
    NSMutableArray *all = [self.tiles mutableCopy] ?: [NSMutableArray array];
    [all addObject:tile];
    self.tiles = all;
}

- (void)buildTiles {
    self.tiles = @[];
    // 横屏 5 列 × 2 行（参考商用点歌台 / 2.png：中间「歌星」竖跨两行）
    [self addTileTitle:@"歌名" subtitle:@"按歌名搜歌 · 点歌" glyph:@"♫"
                colors:@[[self colorR:0.23 g:0.55 b:1.0], [self colorR:0.06 g:0.22 b:0.65]]
                   col:0 row:0 colSpan:1 rowSpan:1 action:@"song"];
    [self addTileTitle:@"拼音" subtitle:@"首字母点歌" glyph:@"A"
                colors:@[[self colorR:0.71 g:0.48 b:1.0], [self colorR:0.29 g:0.17 b:0.71]]
                   col:0 row:1 colSpan:1 rowSpan:1 action:@"pinyin"];
    [self addTileTitle:@"排行" subtitle:@"常唱排行" glyph:@"🏆"
                colors:@[[self colorR:1.0 g:0.70 b:0.28], [self colorR:0.85 g:0.31 b:0.08]]
                   col:1 row:0 colSpan:1 rowSpan:1 action:@"frequent"];
    [self addTileTitle:@"分类" subtitle:@"全部曲库" glyph:@"☰"
                colors:@[[self colorR:0.61 g:0.88 b:0.36], [self colorR:0.12 g:0.54 b:0.30]]
                   col:1 row:1 colSpan:1 rowSpan:1 action:@"category"];
    [self addTileTitle:@"歌星" subtitle:@"按歌手点歌" glyph:@"🎤"
                colors:@[[self colorR:1.0 g:0.49 b:0.70], [self colorR:0.49 g:0.18 b:0.56]]
                   col:2 row:0 colSpan:1 rowSpan:2 action:@"artist"];
    [self addTileTitle:@"云端" subtitle:@"在线云曲库" glyph:@"☁"
                colors:@[[self colorR:0.31 g:0.88 b:0.91], [self colorR:0.06 g:0.42 b:0.62]]
                   col:3 row:0 colSpan:1 rowSpan:1 action:@"cloud"];
    [self addTileTitle:@"新歌" subtitle:@"最新 MV" glyph:@"✦"
                colors:@[[self colorR:0.56 g:0.48 b:1.0], [self colorR:0.23 g:0.16 b:0.65]]
                   col:3 row:1 colSpan:1 rowSpan:1 action:@"new"];
    [self addTileTitle:@"高清MV" subtitle:@"在线 KTV 视频 · 优先超高清" glyph:@"▶"
                colors:@[[self colorR:1.0 g:0.84 b:0.42], [self colorR:0.85 g:0.40 b:0.11]]
                   col:4 row:0 colSpan:1 rowSpan:1 action:@"hd"];
    [self addTileTitle:@"已点" subtitle:@"已点列表" glyph:@"≡"
                colors:@[[self colorR:1.0 g:0.48 b:0.52], [self colorR:0.64 g:0.14 b:0.31]]
                   col:4 row:1 colSpan:1 rowSpan:1 action:@"recent"];
    // 已点角标
    self.queueBadge = [[UILabel alloc] initWithFrame:CGRectZero];
    self.queueBadge.font = [UIFont boldSystemFontOfSize:12.0];
    self.queueBadge.textColor = [UIColor whiteColor];
    self.queueBadge.backgroundColor = [UIColor colorWithWhite:0 alpha:0.35];
    self.queueBadge.textAlignment = NSTextAlignmentCenter;
    self.queueBadge.layer.cornerRadius = 12.0;
    self.queueBadge.clipsToBounds = YES;
    self.queueBadge.hidden = YES;
    [self.view addSubview:self.queueBadge];
}

#pragma mark - Lifecycle

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self updateSubtitle];
    [self updateQueueBadge];
    if (self.pendingPushLibrary && self.pendingArtist.length > 0) {
        NSString *artist = self.pendingArtist;
        self.pendingArtist = nil;
        self.pendingPushLibrary = NO;
        LibraryViewController *lib = [[LibraryViewController alloc] init];
        lib.initialArtist = artist;
        [self.navigationController pushViewController:lib animated:YES];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    // 导航栏隐藏/显示交给目标页面自己决定（曲库/歌手页显示，播放页隐藏），
    // 避免 push 时同一过渡内同时做「显示 + 隐藏」两次导航栏动画导致异常。
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.bgLayer.frame = self.view.bounds;
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    CGFloat top = self.view.safeAreaInsets.top;

    self.titleLabel.frame = CGRectMake(20.0, top + 4.0, w - 300.0, 32.0);
    self.subtitleLabel.frame = CGRectMake(20.0, top + 38.0, w - 300.0, 20.0);

    CGFloat buttonW = 56.0;
    CGFloat gap = 8.0;
    CGFloat totalW = buttonW * (CGFloat)self.topButtons.count + gap * (CGFloat)(self.topButtons.count - 1);
    CGFloat startX = w - 18.0 - totalW;
    for (NSUInteger i = 0; i < self.topButtons.count; i++) {
        self.topButtons[i].frame = CGRectMake(startX + (buttonW + gap) * (CGFloat)i, top + 4.0, buttonW, 50.0);
    }

    CGFloat mosaicTop = top + 68.0;
    CGFloat bottomLimit = h - kKTVControlBarHeight - 12.0;
    CGFloat cols = 5.0;
    CGFloat rows = 2.0;
    CGFloat gapXY = 12.0;
    CGFloat cellW = floor((w - 36.0 - gapXY * (cols - 1.0)) / cols);
    CGFloat cellH = floor((bottomLimit - mosaicTop - gapXY * (rows - 1.0)) / rows);
    if (cellH < 90.0) {
        cellH = 90.0;
    }
    for (KTVTileView *tile in self.tiles) {
        NSInteger tag = tile.tag;
        NSInteger col = tag & 0xF;
        NSInteger row = (tag >> 4) & 0xF;
        NSInteger colSpan = (tag >> 8) & 0xF;
        NSInteger rowSpan = (tag >> 12) & 0xF;
        CGFloat x = 18.0 + (CGFloat)col * (cellW + gapXY);
        CGFloat y = mosaicTop + (CGFloat)row * (cellH + gapXY);
        CGFloat tw = (CGFloat)colSpan * cellW + (CGFloat)(colSpan - 1) * gapXY;
        CGFloat th = (CGFloat)rowSpan * cellH + (CGFloat)(rowSpan - 1) * gapXY;
        tile.frame = CGRectMake(x, y, tw, th);
        if (col == 4 && row == 1) {
            // 已点角标
            if (!self.queueBadge.hidden) {
                self.queueBadge.frame = CGRectMake(x + tw - 56.0, y + 12.0, 44.0, 24.0);
            }
        }
    }
    [self.view bringSubviewToFront:self.queueBadge];
}

- (void)libraryDidChange:(NSNotification *)note {
    [self updateSubtitle];
}

- (void)queueDidChange:(NSNotification *)note {
    [self updateSubtitle];
    [self updateQueueBadge];
    [self.view setNeedsLayout];
}

- (void)updateSubtitle {
    KTVQueueManager *queue = [KTVQueueManager sharedManager];
    NSUInteger count = (NSUInteger)[[DatabaseManager sharedManager] allSongs].count;
    self.subtitleLabel.text = [NSString stringWithFormat:@"本地曲库 %lu 首 · 在线云曲库 酷狗MV · 已点 %lu 首", (unsigned long)count, (unsigned long)queue.queuedCount];
}

- (void)updateQueueBadge {
    NSUInteger n = [KTVQueueManager sharedManager].queuedCount;
    self.queueBadge.hidden = (n == 0);
    self.queueBadge.text = (n > 99) ? @"99+" : [NSString stringWithFormat:@"%lu", (unsigned long)n];
}

#pragma mark - Actions

- (void)topButtonTapped:(UIButton *)sender {
    switch (sender.tag) {
        case 0: // 搜歌
            [self openLibrary:^(LibraryViewController *vc) { vc.focusSearchOnAppear = YES; }];
            break;
        case 1: // 收藏（常唱）
            [self openLibrary:^(LibraryViewController *vc) { vc.initialPreset = 2; }];
            break;
        case 2: // 扫描本地曲库
            [self scanLocalFiles];
            break;
        case 3: // 下载
            [[NSNotificationCenter defaultCenter] postNotificationName:KTVSwitchTabNotification object:nil userInfo:@{@"index": @(3)}];
            break;
        default:
            break;
    }
}

- (void)scanLocalFiles {
    if (self.scanning) {
        return;
    }
    self.scanning = YES;
    __weak typeof(self) weakSelf = self;
    [[LibraryScanner sharedScanner] scanAsyncWithCompletion:^(NSInteger imported, NSInteger updated) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        strongSelf.scanning = NO;
        [strongSelf updateSubtitle];
        NSString *message = (imported == 0 && updated == 0)
            ? @"扫描完成，没有发现新文件。"
            : [NSString stringWithFormat:@"扫描完成：新增 %ld 首，更新 %ld 首。", (long)imported, (long)updated];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"扫描完成" message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [strongSelf presentViewController:alert animated:YES completion:nil];
    }];
}

- (void)openLibrary:(void (^)(LibraryViewController *vc))configure {
    LibraryViewController *vc = [[LibraryViewController alloc] init];
    if (configure) {
        configure(vc);
    }
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)handleTileAction:(NSString *)action {
    if ([action isEqualToString:@"song"]) {
        [self openLibrary:^(LibraryViewController *vc) { vc.focusSearchOnAppear = YES; }];
    } else if ([action isEqualToString:@"artist"]) {
        ArtistListViewController *vc = [[ArtistListViewController alloc] init];
        __weak typeof(self) weakSelf = self;
        vc.onSelect = ^(NSString *artist) {
            typeof(self) strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            strongSelf.pendingArtist = artist;
            strongSelf.pendingPushLibrary = (artist.length > 0);
        };
        [self.navigationController pushViewController:vc animated:YES];
    } else if ([action isEqualToString:@"frequent"]) {
        [self openLibrary:^(LibraryViewController *vc) { vc.initialPreset = 2; }];
    } else if ([action isEqualToString:@"category"]) {
        [self openLibrary:nil];
    } else if ([action isEqualToString:@"pinyin"]) {
        [self openLibrary:^(LibraryViewController *vc) { vc.initialPreset = 3; }];
    } else if ([action isEqualToString:@"cloud"]) {
        [self openLibrary:^(LibraryViewController *vc) { vc.focusSearchOnAppear = YES; }];
    } else if ([action isEqualToString:@"new"]) {
        [self openLibrary:^(LibraryViewController *vc) { vc.initialKeyword = @"新歌"; }];
    } else if ([action isEqualToString:@"hd"]) {
        [self openLibrary:^(LibraryViewController *vc) { vc.initialKeyword = @"KTV"; }];
    } else if ([action isEqualToString:@"recent"]) {
        [[NSNotificationCenter defaultCenter] postNotificationName:KTVSwitchTabNotification object:nil userInfo:@{@"index": @(1)}];
    }
}

@end
