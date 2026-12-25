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
#import "MiniPlayerView.h"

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
        self.layer.cornerRadius = 14.0;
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
        _glyphLabel.font = [UIFont systemFontOfSize:38.0];
        _glyphLabel.textAlignment = NSTextAlignmentLeft;
        _glyphLabel.adjustsFontSizeToFitWidth = YES;
        _glyphLabel.minimumScaleFactor = 0.5;
        [self addSubview:_glyphLabel];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.text = title;
        _titleLabel.font = [UIFont boldSystemFontOfSize:24.0];
        _titleLabel.textColor = [UIColor whiteColor];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_titleLabel];

        _subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _subtitleLabel.text = subtitle;
        _subtitleLabel.font = [UIFont systemFontOfSize:12.5];
        _subtitleLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.82];
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_subtitleLabel];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapped)];
        [self addGestureRecognizer:tap];
    }
    return self;
}

- (void)tapped {
    self.alpha = 0.7;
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
    BOOL tall = (h > 250.0);
    self.glyphLabel.font = [UIFont systemFontOfSize:(tall ? 76.0 : 38.0)];
    self.glyphLabel.frame = CGRectMake(20.0, tall ? 24.0 : 14.0, w - 40.0, tall ? 100.0 : 50.0);
    self.titleLabel.font = [UIFont boldSystemFontOfSize:(tall ? 32.0 : 24.0)];
    self.titleLabel.frame = CGRectMake(20.0, h - (tall ? 80.0 : 60.0), w - 40.0, tall ? 40.0 : 32.0);
    self.subtitleLabel.frame = CGRectMake(20.0, h - (tall ? 40.0 : 27.0), w - 40.0, 18.0);
}

@end

#pragma mark - Home view controller

@interface KTVHomeViewController ()
@property (nonatomic, strong) CAGradientLayer *bgLayer;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) NSArray<UIButton *> *topButtons;
@property (nonatomic, strong) NSArray<KTVTileView *> *tiles;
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

    // 标题
    self.titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.titleLabel.text = @"KTV 点歌台";
    self.titleLabel.font = [UIFont boldSystemFontOfSize:26.0];
    self.titleLabel.textColor = [UIColor whiteColor];
    [self.view addSubview:self.titleLabel];

    self.subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.subtitleLabel.font = [UIFont systemFontOfSize:12.5];
    self.subtitleLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.72];
    self.subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.view addSubview:self.subtitleLabel];

    // 右上角图标：搜歌 / 收藏 / 扫描 / 下载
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
        button.titleLabel.font = [UIFont systemFontOfSize:11.5];
        button.titleLabel.numberOfLines = 2;
        button.titleLabel.textAlignment = NSTextAlignmentCenter;
        button.titleLabel.lineBreakMode = NSLineBreakByWordWrapping;
        button.tag = (NSInteger)i;
        [button addTarget:self action:@selector(topButtonTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.view addSubview:button];
        [buttons addObject:button];
    }
    self.topButtons = buttons;

    // 彩色磁贴
    [self buildTiles];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryDidChange:)
                                                 name:LibraryDidChangeNotification
                                               object:nil];
    [self updateSubtitle];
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
    // 第一行：歌名 (1x2 蓝) | 歌星 (1x2 粉) | 排行 (1x1 橙) / 分类 (1x1 绿)
    [self addTileTitle:@"歌名" subtitle:@"按歌名搜歌" glyph:@"🎵"
                colors:@[[self colorR:0.10 g:0.52 b:0.96], [self colorR:0.04 g:0.30 b:0.72]]
                   col:0 row:0 colSpan:1 rowSpan:2 action:@"song"];
    [self addTileTitle:@"歌星" subtitle:@"按歌手点歌" glyph:@"🎤"
                colors:@[[self colorR:0.93 g:0.42 b:0.55], [self colorR:0.62 g:0.22 b:0.52]]
                   col:1 row:0 colSpan:1 rowSpan:2 action:@"artist"];
    [self addTileTitle:@"排行" subtitle:@"常唱排行" glyph:@"🏆"
                colors:@[[self colorR:0.98 g:0.65 b:0.16], [self colorR:0.86 g:0.34 b:0.08]]
                   col:2 row:0 colSpan:1 rowSpan:1 action:@"frequent"];
    [self addTileTitle:@"分类" subtitle:@"全部曲库" glyph:@"🗂"
                colors:@[[self colorR:0.56 g:0.76 b:0.12], [self colorR:0.30 g:0.55 b:0.08]]
                   col:2 row:1 colSpan:1 rowSpan:1 action:@"category"];
    // 第三行：拼音 (紫) | 云端 (青) | 新歌 (蓝紫)
    [self addTileTitle:@"拼音" subtitle:@"首字母点歌" glyph:@"🔤"
                colors:@[[self colorR:0.66 g:0.32 b:0.86], [self colorR:0.44 g:0.18 b:0.66]]
                   col:0 row:2 colSpan:1 rowSpan:1 action:@"pinyin"];
    [self addTileTitle:@"云端" subtitle:@"在线云曲库" glyph:@"☁️"
                colors:@[[self colorR:0.14 g:0.70 b:0.80], [self colorR:0.06 g:0.42 b:0.62]]
                   col:1 row:2 colSpan:1 rowSpan:1 action:@"cloud"];
    [self addTileTitle:@"新歌" subtitle:@"最新 MV" glyph:@"🆕"
                colors:@[[self colorR:0.50 g:0.36 b:0.92], [self colorR:0.30 g:0.18 b:0.72]]
                   col:2 row:2 colSpan:1 rowSpan:1 action:@"new"];
    // 第四行：高清MV (2x1 金橙) | 已点 (1x1 红)
    [self addTileTitle:@"高清MV" subtitle:@"在线 KTV 视频 · 下载原唱+伴唱" glyph:@"🎬"
                colors:@[[self colorR:0.96 g:0.70 b:0.24], [self colorR:0.82 g:0.36 b:0.10]]
                   col:0 row:3 colSpan:2 rowSpan:1 action:@"hd"];
    [self addTileTitle:@"已点" subtitle:@"最近播放" glyph:@"📝"
                colors:@[[self colorR:0.92 g:0.36 b:0.36], [self colorR:0.66 g:0.16 b:0.32]]
                   col:2 row:3 colSpan:1 rowSpan:1 action:@"recent"];
}

#pragma mark - Lifecycle

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:YES animated:animated];
    [self updateSubtitle];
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
    [self.navigationController setNavigationBarHidden:NO animated:animated];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    self.bgLayer.frame = self.view.bounds;
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    CGFloat top = self.view.safeAreaInsets.top;

    self.titleLabel.frame = CGRectMake(18.0, top + 6.0, w - 260.0, 34.0);
    self.subtitleLabel.frame = CGRectMake(18.0, top + 40.0, w - 260.0, 20.0);

    CGFloat buttonW = 54.0;
    CGFloat gap = 2.0;
    CGFloat totalW = buttonW * (CGFloat)self.topButtons.count + gap * (CGFloat)(self.topButtons.count - 1);
    CGFloat startX = w - 12.0 - totalW;
    for (NSUInteger i = 0; i < self.topButtons.count; i++) {
        self.topButtons[i].frame = CGRectMake(startX + (buttonW + gap) * (CGFloat)i, top + 4.0, buttonW, 52.0);
    }

    CGFloat mosaicTop = top + 74.0;
    CGFloat bottomLimit = h - kMiniPlayerHeight - 12.0;
    CGFloat cellW = floor((w - 28.0 - 20.0) / 3.0);
    CGFloat cellH = floor((bottomLimit - mosaicTop - 30.0) / 4.0);
    for (KTVTileView *tile in self.tiles) {
        NSInteger tag = tile.tag;
        NSInteger col = tag & 0xF;
        NSInteger row = (tag >> 4) & 0xF;
        NSInteger colSpan = (tag >> 8) & 0xF;
        NSInteger rowSpan = (tag >> 12) & 0xF;
        CGFloat x = 14.0 + (CGFloat)col * (cellW + 10.0);
        CGFloat y = mosaicTop + (CGFloat)row * (cellH + 10.0);
        CGFloat tw = (CGFloat)colSpan * cellW + (CGFloat)(colSpan - 1) * 10.0;
        CGFloat th = (CGFloat)rowSpan * cellH + (CGFloat)(rowSpan - 1) * 10.0;
        tile.frame = CGRectMake(x, y, tw, th);
    }
}

- (void)libraryDidChange:(NSNotification *)note {
    [self updateSubtitle];
}

- (void)updateSubtitle {
    NSUInteger count = (NSUInteger)[[DatabaseManager sharedManager] allSongs].count;
    self.subtitleLabel.text = [NSString stringWithFormat:@"本地曲库 %lu 首 · 在线云曲库 酷狗MV · 点歌可选本机播放或投屏", (unsigned long)count];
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
            self.tabBarController.selectedIndex = 2;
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
        [self openLibrary:^(LibraryViewController *vc) { vc.initialPreset = 1; }];
    }
}

@end
