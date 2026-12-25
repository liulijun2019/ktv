//
//  LibraryViewController.m
//  KaraokeCast
//

#import "LibraryViewController.h"
#import "KTVSongCardCell.h"
#import "KTVOnlineCardCell.h"
#import "KTVSectionHeaderView.h"
#import "ArtistListViewController.h"
#import "CastDeviceViewController.h"
#import "NowPlayingViewController.h"
#import "MiniPlayerView.h"
#import "CacheManager.h"
#import "DatabaseManager.h"
#import "LibraryScanner.h"
#import "SearchEngine.h"
#import "DLNAManager.h"
#import "OnlineSearchService.h"
#import "SongPairDownloader.h"
#import "KTVQueueManager.h"
#import "KTVControlBar.h"
#import "DownloadManager.h"
#import "NetworkUtils.h"
#import "SongNameUtil.h"
#import "PinyinHelper.h"

typedef NS_ENUM(NSInteger, KTVCategory) {
    KTVCategoryAll = 0,
    KTVCategoryRecent,
    KTVCategoryFrequent,
    KTVCategoryArtist,
    KTVCategoryPinyin,
};

static NSString * const kLocalCellId = @"KTVSongCardCell";
static NSString * const kOnlineCellId = @"KTVOnlineCardCell";
static NSString * const kHeaderId = @"KTVSectionHeaderView";

@interface LibraryViewController () <UISearchBarDelegate, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UIScrollView *chipScroll;
@property (nonatomic, strong) UIScrollView *pinyinScroll;
@property (nonatomic, strong) UIScrollView *hotScroll;
@property (nonatomic, strong) NSArray<UIButton *> *hotButtons;
@property (nonatomic, strong) NSArray<UIButton *> *chips;
@property (nonatomic, strong) UIButton *artistChip;
@property (nonatomic, strong) UIButton *pinyinChip;
@property (nonatomic, strong) NSArray<UIButton *> *letterButtons;
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UILabel *toastLabel;
@property (nonatomic, strong) UIBarButtonItem *scanButton;

@property (nonatomic, assign) KTVCategory category;
@property (nonatomic, copy) NSString *artistFilter;
@property (nonatomic, copy) NSString *pinyinLetter;
@property (nonatomic, copy) NSString *searchKeyword;
@property (nonatomic, strong) NSArray<Song *> *localSongs;
@property (nonatomic, strong) NSArray<OnlineSong *> *onlineSongs;
@property (nonatomic, copy) NSString *onlineStatus;
@property (nonatomic, assign) BOOL onlineSearching;
@property (nonatomic, assign) NSInteger onlineGeneration;
@property (nonatomic, assign) NSInteger toastGeneration;

@property (nonatomic, strong) NSTimer *searchTimer;
@property (nonatomic, strong) NSTimer *onlineTimer;
@property (nonatomic, assign) BOOL scanning;
@property (nonatomic, assign) BOOL didAutoRun;
@end

@implementation LibraryViewController

- (instancetype)init {
    self = [super initWithNibName:nil bundle:nil];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"KTV 点歌台";
    self.edgesForExtendedLayout = UIRectEdgeNone;
    self.view.backgroundColor = [UIColor colorWithRed:0.035 green:0.05 blue:0.10 alpha:1.0];

    self.category = KTVCategoryAll;
    self.artistFilter = @"";
    self.pinyinLetter = @"";
    self.searchKeyword = @"";
    self.localSongs = @[];
    self.onlineSongs = @[];
    self.onlineStatus = @"";

    self.scanButton = [[UIBarButtonItem alloc] initWithTitle:@"扫描" style:UIBarButtonItemStylePlain target:self action:@selector(scanTapped)];
    self.navigationItem.rightBarButtonItem = self.scanButton;

    // ---------- 搜索框 ----------
    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectZero];
    self.searchBar.delegate = self;
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.barStyle = UIBarStyleBlack;
    self.searchBar.backgroundColor = [UIColor clearColor];
    self.searchBar.tintColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0];
    self.searchBar.placeholder = @"搜歌名 / 歌手 / 拼音首字母（如 zjl），在线点歌自动下原唱+伴唱";
    [self.view addSubview:self.searchBar];

    // ---------- 分类标签 ----------
    self.chipScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.chipScroll.showsHorizontalScrollIndicator = NO;
    self.chipScroll.backgroundColor = [UIColor clearColor];
    [self.view addSubview:self.chipScroll];

    UIButton *allChip = [self makeChipWithTitle:@"全部" tag:KTVCategoryAll];
    UIButton *recentChip = [self makeChipWithTitle:@"最近" tag:KTVCategoryRecent];
    UIButton *frequentChip = [self makeChipWithTitle:@"常唱" tag:KTVCategoryFrequent];
    self.artistChip = [self makeChipWithTitle:@"歌手" tag:KTVCategoryArtist];
    self.pinyinChip = [self makeChipWithTitle:@"拼音" tag:KTVCategoryPinyin];
    self.chips = @[allChip, recentChip, frequentChip, self.artistChip, self.pinyinChip];
    for (UIButton *chip in self.chips) {
        [self.chipScroll addSubview:chip];
    }

    // ---------- 拼音 A-Z 字母条（点「拼音」后展开） ----------
    self.pinyinScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.pinyinScroll.showsHorizontalScrollIndicator = NO;
    self.pinyinScroll.backgroundColor = [UIColor clearColor];
    self.pinyinScroll.hidden = YES;
    [self.view addSubview:self.pinyinScroll];
    [self buildPinyinBar];
    [self buildHotBar];

    // ---------- 卡片网格 ----------
    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    layout.minimumInteritemSpacing = 12.0;
    layout.minimumLineSpacing = 11.0;
    layout.sectionInset = UIEdgeInsetsMake(10.0, 18.0, 10.0, 18.0);
    self.collectionView = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.collectionView.backgroundColor = [UIColor clearColor];
    self.collectionView.dataSource = self;
    self.collectionView.delegate = self;
    self.collectionView.alwaysBounceVertical = YES;
    self.collectionView.contentInset = UIEdgeInsetsMake(0, 0, kKTVControlBarHeight, 0);
    self.collectionView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, kKTVControlBarHeight, 0);
    [self.collectionView registerClass:[KTVSongCardCell class] forCellWithReuseIdentifier:kLocalCellId];
    [self.collectionView registerClass:[KTVOnlineCardCell class] forCellWithReuseIdentifier:kOnlineCellId];
    [self.collectionView registerClass:[KTVSectionHeaderView class]
            forSupplementaryViewOfKind:UICollectionElementKindSectionHeader
                   withReuseIdentifier:kHeaderId];
    [self.view addSubview:self.collectionView];

    // 空状态
    UIView *emptyContainer = [[UIView alloc] initWithFrame:CGRectZero];
    emptyContainer.backgroundColor = [UIColor clearColor];
    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.font = [UIFont systemFontOfSize:16.0];
    self.emptyLabel.textColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
    [emptyContainer addSubview:self.emptyLabel];
    self.collectionView.backgroundView = emptyContainer;

    // 轻提示
    self.toastLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.toastLabel.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.86];
    self.toastLabel.textColor = [UIColor whiteColor];
    self.toastLabel.font = [UIFont systemFontOfSize:14.0];
    self.toastLabel.numberOfLines = 0;
    self.toastLabel.textAlignment = NSTextAlignmentCenter;
    self.toastLabel.layer.cornerRadius = 10.0;
    self.toastLabel.clipsToBounds = YES;
    self.toastLabel.hidden = YES;
    [self.view addSubview:self.toastLabel];

    [self updateChips];
    [self updateEmptyState];

    // 应用首页磁贴传入的预设
    if (self.initialArtist.length > 0) {
        self.artistFilter = self.initialArtist;
        self.category = KTVCategoryArtist;
    }
    if (self.initialPreset == 1) {
        self.category = KTVCategoryRecent;
    } else if (self.initialPreset == 2) {
        self.category = KTVCategoryFrequent;
    } else if (self.initialPreset == 3) {
        self.category = KTVCategoryPinyin;
        self.pinyinScroll.hidden = NO;
    }
    if (self.initialKeyword.length > 0) {
        self.searchBar.text = self.initialKeyword;
        self.searchKeyword = self.initialKeyword;
    }
    if (self.initialPreset == 1) {
        self.title = @"已点歌曲";
    } else if (self.initialPreset == 2) {
        self.title = @"排行榜";
    } else if (self.initialPreset == 3) {
        self.title = @"拼音点歌";
    } else if ([self.initialKeyword isEqualToString:@"KTV"]) {
        self.title = @"高清 MV";
    } else if (self.initialKeyword.length > 0) {
        self.title = self.initialKeyword;
    } else if (self.initialArtist.length > 0) {
        self.title = @"歌手点歌";
    } else if (self.focusSearchOnAppear) {
        self.title = @"搜歌";
    } else {
        self.title = @"曲库";
    }
    [self updateChips];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryDidChange:)
                                                 name:LibraryDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(downloadDidUpdate:)
                                                 name:DownloadManagerDidUpdateNotification
                                               object:nil];
}

- (void)dealloc {
    [self.searchTimer invalidate];
    [self.onlineTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.navigationController.isNavigationBarHidden) {
        [self.navigationController setNavigationBarHidden:NO animated:animated];
    }
    [self reloadFromDB];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.didAutoRun) {
        return;
    }
    self.didAutoRun = YES;
    if (self.searchKeyword.length > 0) {
        [self startOnlineSearch];
    } else if (self.focusSearchOnAppear) {
        [self.searchBar becomeFirstResponder];
    }
}

#pragma mark - Layout

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    self.searchBar.frame = CGRectMake(0.0, 0.0, w, 52.0);
    self.chipScroll.frame = CGRectMake(0.0, 52.0, w, 44.0);
    CGFloat top = 96.0;
    if (!self.pinyinScroll.hidden) {
        self.pinyinScroll.frame = CGRectMake(0.0, top, w, 42.0);
        top += 42.0;
    }
    if (!self.hotScroll.hidden) {
        self.hotScroll.frame = CGRectMake(0.0, top, w, 40.0);
        top += 40.0;
    }
    self.collectionView.frame = CGRectMake(0.0, top, w, h - top);

    // 空状态文字
    self.emptyLabel.frame = CGRectMake(32.0, 36.0, w - 64.0, 360.0);

    // 轻提示（悬浮在迷你播放条上方）
    if (!self.toastLabel.hidden) {
        [self layoutToast];
    }
}

- (void)layoutToast {
    CGFloat w = self.view.bounds.size.width;
    CGFloat maxWidth = w - 60.0;
    CGSize fit = [self.toastLabel sizeThatFits:CGSizeMake(maxWidth - 32.0, 300.0)];
    CGFloat tw = MIN(maxWidth, ceil(fit.width) + 32.0);
    CGFloat th = ceil(fit.height) + 20.0;
    CGFloat ty = self.view.bounds.size.height - kMiniPlayerHeight - 16.0 - th;
    self.toastLabel.frame = CGRectMake((w - tw) / 2.0, MAX(8.0, ty), tw, th);
}

#pragma mark - Chips & Pinyin bar

- (UIButton *)makeChipWithTitle:(NSString *)title tag:(NSInteger)tag {
    UIButton *chip = [UIButton buttonWithType:UIButtonTypeCustom];
    [chip setTitle:title forState:UIControlStateNormal];
    chip.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
    chip.layer.cornerRadius = 16.0;
    chip.layer.borderWidth = 1.0;
    chip.tag = tag;
    [chip addTarget:self action:@selector(chipTapped:) forControlEvents:UIControlEventTouchUpInside];
    return chip;
}

- (void)buildPinyinBar {
    NSString *letters = @"ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    for (NSUInteger i = 0; i < letters.length; i++) {
        NSString *letter = [letters substringWithRange:NSMakeRange(i, 1)];
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        [button setTitle:letter forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
        button.layer.cornerRadius = 15.0;
        button.layer.borderWidth = 1.0;
        button.tag = (NSInteger)i;
        [button addTarget:self action:@selector(letterTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.pinyinScroll addSubview:button];
        [buttons addObject:button];
    }
    self.letterButtons = buttons;
    [self layoutPinyinLetters];
    [self updateLetterStyles];
}

- (void)buildHotBar {
    self.hotScroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
    self.hotScroll.showsHorizontalScrollIndicator = NO;
    self.hotScroll.hidden = YES;
    [self.view addSubview:self.hotScroll];

    NSArray<NSString *> *keywords = @[@"晴天", @"周杰伦", @"KTV伴奏", @"新歌", @"海阔天空", @"小幸运"];
    NSMutableArray<UIButton *> *buttons = [NSMutableArray array];
    for (NSUInteger i = 0; i < keywords.count; i++) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        [button setTitle:keywords[i] forState:UIControlStateNormal];
        [button setTitleColor:[UIColor colorWithRed:0.82 green:0.85 blue:0.93 alpha:1.0] forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:12.5];
        button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
        button.layer.cornerRadius = 15.0;
        button.layer.borderWidth = 1.0;
        button.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
        button.tag = (NSInteger)i;
        [button addTarget:self action:@selector(hotTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.hotScroll addSubview:button];
        [buttons addObject:button];
    }
    self.hotButtons = buttons;
    [self layoutHotBar];
}

- (void)layoutHotBar {
    CGFloat x = 16.0;
    CGFloat h = 30.0;
    for (UIButton *button in self.hotButtons) {
        NSString *title = [button titleForState:UIControlStateNormal] ?: @"";
        NSDictionary *attrs = @{NSFontAttributeName: button.titleLabel.font ?: [UIFont systemFontOfSize:12.5]};
        CGSize ts = [title boundingRectWithSize:CGSizeMake(300.0, h) options:NSStringDrawingUsesLineFragmentOrigin attributes:attrs context:nil].size;
        CGFloat bw = MAX(48.0, ceil(ts.width) + 24.0);
        button.frame = CGRectMake(x, 5.0, bw, h);
        x += bw + 7.0;
    }
    self.hotScroll.contentSize = CGSizeMake(x + 4.0, 40.0);
}

- (void)hotTapped:(UIButton *)sender {
    NSString *kw = [sender titleForState:UIControlStateNormal] ?: @"";
    self.searchBar.text = kw;
    self.searchKeyword = kw;
    [self.searchTimer invalidate];
    [self.onlineTimer invalidate];
    [self reloadFromDB];
    if (kw.length > 0) {
        [self startOnlineSearch];
    }
}

- (void)layoutPinyinLetters {
    CGFloat x = 12.0;
    for (UIButton *button in self.letterButtons) {
        button.frame = CGRectMake(x, 6.0, 32.0, 30.0);
        x += 32.0 + 4.0;
    }
    self.pinyinScroll.contentSize = CGSizeMake(x + 4.0, 42.0);
}

- (void)updateLetterStyles {
    for (UIButton *button in self.letterButtons) {
        NSString *letter = [button titleForState:UIControlStateNormal] ?: @"";
        BOOL selected = (self.pinyinLetter.length > 0 && [letter isEqualToString:self.pinyinLetter]);
        if (selected) {
            button.backgroundColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0];
            [button setTitleColor:[UIColor colorWithRed:0.17 green:0.11 blue:0.02 alpha:1.0] forState:UIControlStateNormal];
            button.layer.borderColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0].CGColor;
        } else {
            button.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
            [button setTitleColor:[UIColor colorWithRed:0.76 green:0.80 blue:0.88 alpha:1.0] forState:UIControlStateNormal];
            button.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
        }
    }
}

- (void)styleChip:(UIButton *)chip selected:(BOOL)selected {
    if (selected) {
        chip.backgroundColor = [UIColor colorWithRed:0.545 green:0.424 blue:1.0 alpha:1.0];
        [chip setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        chip.layer.borderColor = [UIColor clearColor].CGColor;
    } else {
        chip.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
        [chip setTitleColor:[UIColor colorWithRed:0.76 green:0.80 blue:0.88 alpha:1.0] forState:UIControlStateNormal];
        chip.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
    }
}

- (NSString *)shortName:(NSString *)name max:(NSUInteger)max {
    if (name.length <= max) {
        return name;
    }
    return [[name substringToIndex:max] stringByAppendingString:@"…"];
}

- (void)updateChips {
    [self.artistChip setTitle:(self.artistFilter.length > 0 ? [NSString stringWithFormat:@"歌手：%@", [self shortName:self.artistFilter max:6]] : @"歌手")
                     forState:UIControlStateNormal];
    [self.pinyinChip setTitle:(self.pinyinLetter.length > 0 ? [NSString stringWithFormat:@"拼音：%@", self.pinyinLetter] : @"拼音")
                     forState:UIControlStateNormal];
    for (UIButton *chip in self.chips) {
        BOOL selected = NO;
        if (chip.tag == KTVCategoryAll) {
            selected = (self.category == KTVCategoryAll) && self.artistFilter.length == 0;
        } else if (chip.tag == KTVCategoryRecent) {
            selected = (self.category == KTVCategoryRecent);
        } else if (chip.tag == KTVCategoryFrequent) {
            selected = (self.category == KTVCategoryFrequent);
        } else if (chip.tag == KTVCategoryArtist) {
            selected = (self.artistFilter.length > 0) || self.category == KTVCategoryArtist;
        } else if (chip.tag == KTVCategoryPinyin) {
            selected = !self.pinyinScroll.hidden || self.pinyinLetter.length > 0;
        }
        [self styleChip:chip selected:selected];
    }
    [self layoutChips];
}

- (void)layoutChips {
    CGFloat x = 12.0;
    CGFloat height = 32.0;
    NSDictionary *attrs = @{NSFontAttributeName: [UIFont boldSystemFontOfSize:15.0]};
    for (UIButton *chip in self.chips) {
        NSString *title = [chip titleForState:UIControlStateNormal] ?: @"";
        CGSize textSize = [title boundingRectWithSize:CGSizeMake(400.0, height)
                                              options:NSStringDrawingUsesLineFragmentOrigin
                                           attributes:attrs
                                              context:nil].size;
        CGFloat chipWidth = MAX(60.0, ceil(textSize.width) + 26.0);
        chip.frame = CGRectMake(x, 6.0, chipWidth, height);
        x += chipWidth + 8.0;
    }
    self.chipScroll.contentSize = CGSizeMake(x + 4.0, 44.0);
}

- (void)chipTapped:(UIButton *)sender {
    [self.searchBar resignFirstResponder];
    switch (sender.tag) {
        case KTVCategoryAll:
            self.category = KTVCategoryAll;
            self.artistFilter = @"";
            self.pinyinLetter = @"";
            self.pinyinScroll.hidden = YES;
            [self.view setNeedsLayout];
            [self reloadFromDB];
            break;
        case KTVCategoryRecent:
            self.category = KTVCategoryRecent;
            self.pinyinLetter = @"";
            self.pinyinScroll.hidden = YES;
            [self.view setNeedsLayout];
            [self reloadFromDB];
            break;
        case KTVCategoryFrequent:
            self.category = KTVCategoryFrequent;
            self.pinyinLetter = @"";
            self.pinyinScroll.hidden = YES;
            [self.view setNeedsLayout];
            [self reloadFromDB];
            break;
        case KTVCategoryArtist: {
            self.category = KTVCategoryArtist;
            self.pinyinLetter = @"";
            self.pinyinScroll.hidden = YES;
            [self.view setNeedsLayout];
            ArtistListViewController *vc = [[ArtistListViewController alloc] init];
            vc.selectedArtist = self.artistFilter ?: @"";
            __weak typeof(self) weakSelf = self;
            vc.onSelect = ^(NSString *artist) {
                typeof(self) strongSelf = weakSelf;
                if (!strongSelf) {
                    return;
                }
                strongSelf.artistFilter = artist ?: @"";
                if (strongSelf.artistFilter.length == 0) {
                    strongSelf.category = KTVCategoryAll;
                }
                [strongSelf reloadFromDB];
            };
            [self.navigationController pushViewController:vc animated:YES];
            break;
        }
        case KTVCategoryPinyin: {
            BOOL show = self.pinyinScroll.hidden;
            self.pinyinScroll.hidden = !show;
            if (show) {
                self.category = KTVCategoryPinyin;
            } else {
                self.pinyinLetter = @"";
                self.category = KTVCategoryAll;
            }
            [self.view setNeedsLayout];
            [self updateLetterStyles];
            [self reloadFromDB];
            break;
        }
        default:
            break;
    }
}

- (void)letterTapped:(UIButton *)sender {
    NSString *letter = [sender titleForState:UIControlStateNormal] ?: @"";
    if ([self.pinyinLetter isEqualToString:letter]) {
        self.pinyinLetter = @"";
    } else {
        self.pinyinLetter = letter;
    }
    [self updateLetterStyles];
    [self reloadFromDB];
}

#pragma mark - Data

- (void)libraryDidChange:(NSNotification *)note {
    [self reloadFromDB];
}

- (void)downloadDidUpdate:(NSNotification *)note {
    [self refreshVisibleCells];
}

- (NSArray<Song *> *)recentSongsFrom:(NSArray<Song *> *)songs {
    NSMutableArray *withDate = [NSMutableArray array];
    for (Song *song in songs) {
        if (song.lastPlayedAt) {
            [withDate addObject:song];
        }
    }
    [withDate sortUsingComparator:^NSComparisonResult(Song *a, Song *b) {
        return [b.lastPlayedAt compare:a.lastPlayedAt];
    }];
    if (withDate.count > 100) {
        return [withDate subarrayWithRange:NSMakeRange(0, 100)];
    }
    return withDate;
}

- (NSArray<Song *> *)frequentSongsFrom:(NSArray<Song *> *)songs {
    NSMutableArray *played = [NSMutableArray array];
    for (Song *song in songs) {
        if (song.playCount > 0) {
            [played addObject:song];
        }
    }
    [played sortUsingComparator:^NSComparisonResult(Song *a, Song *b) {
        if (a.playCount != b.playCount) {
            return a.playCount > b.playCount ? NSOrderedAscending : NSOrderedDescending;
        }
        NSDate *da = a.lastPlayedAt ?: [NSDate distantPast];
        NSDate *db = b.lastPlayedAt ?: [NSDate distantPast];
        return [db compare:da];
    }];
    if (played.count > 100) {
        return [played subarrayWithRange:NSMakeRange(0, 100)];
    }
    return played;
}

- (NSArray<Song *> *)filterSongs:(NSArray<Song *> *)songs byPinyinLetter:(NSString *)letter {
    NSMutableArray<Song *> *out = [NSMutableArray array];
    NSString *lowerLetter = [letter lowercaseString];
    for (Song *song in songs) {
        NSString *abbr = [[song.pinyinAbbr ?: @"" lowercaseString]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (abbr.length == 0) {
            abbr = [[PinyinHelper pinyinAbbreviationForString:[NSString stringWithFormat:@"%@ %@", song.title ?: @"", song.artist ?: @""]] lowercaseString];
        }
        if ([abbr hasPrefix:lowerLetter]) {
            [out addObject:song];
        }
    }
    return out;
}

- (void)reloadFromDB {
    NSString *keyword = self.searchKeyword ?: @"";
    DatabaseManager *db = [DatabaseManager sharedManager];
    NSArray<Song *> *result = @[];

    if (keyword.length > 0) {
        result = [[SearchEngine sharedEngine] searchKeyword:keyword limit:200];
    } else {
        KTVCategory scope = self.category;
        if (self.artistFilter.length > 0) {
            NSArray<Song *> *byArtist = [db songsByArtist:self.artistFilter];
            if (scope == KTVCategoryRecent) {
                result = [self recentSongsFrom:byArtist];
            } else if (scope == KTVCategoryFrequent) {
                result = [self frequentSongsFrom:byArtist];
            } else {
                result = byArtist;
            }
        } else {
            if (scope == KTVCategoryRecent) {
                result = [db recentSongsWithLimit:100];
            } else if (scope == KTVCategoryFrequent) {
                result = [db frequentSongsWithLimit:100];
            } else {
                result = [db allSongs];
            }
        }
    }

    if (self.artistFilter.length > 0 && keyword.length > 0) {
        NSMutableArray<Song *> *filtered = [NSMutableArray array];
        for (Song *song in result) {
            if ([song.artist isEqualToString:self.artistFilter]) {
                [filtered addObject:song];
            }
        }
        result = filtered;
    }
    if (self.pinyinLetter.length > 0) {
        result = [self filterSongs:result byPinyinLetter:self.pinyinLetter];
    }

    self.localSongs = result ?: @[];
    self.hotScroll.hidden = (self.searchKeyword.length > 0);
    [self.collectionView reloadData];
    [self updateEmptyState];
    [self updateChips];
    [self.view setNeedsLayout];
}

#pragma mark - Online cloud search (酷狗MV)

- (void)resetOnlineSearch {
    self.onlineGeneration++;
    self.onlineTimer = nil;
    self.onlineSearching = NO;
    self.onlineSongs = @[];
    self.onlineStatus = @"";
    [self.collectionView reloadData];
    [self updateEmptyState];
}

- (void)startOnlineSearch {
    NSString *keyword = self.searchKeyword ?: @"";
    if (keyword.length == 0) {
        [self resetOnlineSearch];
        return;
    }
    self.onlineSearching = YES;
    self.onlineSongs = @[];
    self.onlineStatus = @"正在搜索…";
    [self.collectionView reloadData];
    [self updateEmptyState];

    NSInteger gen = ++self.onlineGeneration;
    __weak typeof(self) weakSelf = self;
    [[OnlineSearchService sharedService] searchKeyword:keyword videoOnly:YES count:20 completion:^(NSArray<OnlineSong *> *songs, APISource *source, NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf || gen != strongSelf.onlineGeneration) {
            return;
        }
        strongSelf.onlineSearching = NO;
        if (error) {
            strongSelf.onlineSongs = @[];
            strongSelf.onlineStatus = [NSString stringWithFormat:@"搜索失败：%@", error.localizedDescription ?: @"网络异常"];
        } else {
            strongSelf.onlineSongs = songs ?: @[];
            if (strongSelf.onlineSongs.count > 0) {
                strongSelf.onlineStatus = [NSString stringWithFormat:@"%@ · %lu 条 · 点「下载 原唱+伴唱」自动配对", source.name ?: @"在线", (unsigned long)strongSelf.onlineSongs.count];
            } else {
                strongSelf.onlineStatus = @"没找到相关视频，换个关键词试试";
            }
        }
        [strongSelf.collectionView reloadData];
        [strongSelf updateEmptyState];
    }];
}

- (void)updateEmptyState {
    BOOL hasContent = self.localSongs.count > 0 || self.onlineSongs.count > 0 || self.onlineSearching;
    self.emptyLabel.hidden = hasContent;
    if (hasContent) {
        return;
    }
    NSString *keyword = self.searchKeyword ?: @"";
    if (keyword.length > 0) {
        self.emptyLabel.text = [NSString stringWithFormat:@"没找到「%@」相关的歌曲或视频\n\n换个关键词试试：如「歌名 歌手」「晴天」\n或到「在线」页切换到音频模式搜索伴奏音频", keyword];
    } else if (self.artistFilter.length > 0) {
        self.emptyLabel.text = [NSString stringWithFormat:@"歌手「%@」在当前筛选下暂无歌曲", self.artistFilter];
    } else if (self.pinyinLetter.length > 0) {
        self.emptyLabel.text = [NSString stringWithFormat:@"本地曲库没有拼音首字母以「%@」开头的歌曲\n\n可以点「全部」查看所有歌曲，或在上方搜索在线云曲库", self.pinyinLetter];
    } else if (self.category == KTVCategoryRecent) {
        self.emptyLabel.text = @"还没有播放记录\n\n投屏播放过的歌曲会出现在这里";
    } else if (self.category == KTVCategoryFrequent) {
        self.emptyLabel.text = @"还没有播放记录\n\n播放次数最多的歌曲会出现在这里";
    } else {
        self.emptyLabel.text = @"曲库还是空的\n\n① 在上方搜索框输入歌名或歌手，在线云曲库会列出 MV，点「下载 原唱+伴唱」自动下载原唱和伴唱视频\n② 或到「在线」页搜索下载音频/视频\n③ 或用爱思助手文件共享把文件放入 Documents 的 vocal / inst / lrc / covers，再点右上角「扫描」";
    }
}

#pragma mark - Search bar

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    NSString *keyword = [searchText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    self.searchKeyword = keyword;
    [self.searchTimer invalidate];
    [self.onlineTimer invalidate];

    __weak typeof(self) weakSelf = self;
    self.searchTimer = [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:NO block:^(NSTimer *timer) {
        [weakSelf reloadFromDB];
    }];
    if (keyword.length == 0) {
        [self resetOnlineSearch];
    } else {
        // 立即清掉旧结果并在在线分区头显示「正在搜索…」，防抖后再发请求
        self.onlineSongs = @[];
        self.onlineSearching = YES;
        self.onlineStatus = @"正在搜索…";
        [self.collectionView reloadData];
        [self updateEmptyState];
        self.onlineTimer = [NSTimer scheduledTimerWithTimeInterval:0.55 repeats:NO block:^(NSTimer *timer) {
            [weakSelf startOnlineSearch];
        }];
    }
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [self.searchTimer invalidate];
    [self.onlineTimer invalidate];
    [searchBar resignFirstResponder];
    searchBar.showsCancelButton = (searchBar.text.length > 0);
    self.searchKeyword = [searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [self reloadFromDB];
    if (self.searchKeyword.length > 0) {
        [self startOnlineSearch];
    } else {
        [self resetOnlineSearch];
    }
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
    [self.searchTimer invalidate];
    [self.onlineTimer invalidate];
    searchBar.text = @"";
    searchBar.showsCancelButton = NO;
    [searchBar resignFirstResponder];
    self.searchKeyword = @"";
    [self reloadFromDB];
    [self resetOnlineSearch];
}

- (void)searchBarTextDidBeginEditing:(UISearchBar *)searchBar {
    searchBar.showsCancelButton = YES;
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    [self.searchBar resignFirstResponder];
}

#pragma mark - Sections

- (BOOL)showsLocalSection {
    return self.localSongs.count > 0;
}

- (BOOL)showsOnlineSection {
    return self.searchKeyword.length > 0;
}

/// 用与下载器一致的基础名判断某首在线歌曲是否正在下载 / 已在曲库
- (KTVOnlineCardState)onlineStateForSong:(OnlineSong *)song {
    DatabaseManager *db = [DatabaseManager sharedManager];
    NSString *clean = [song cleanTitle];
    Song *local = [db songWithTitle:clean artist:song.artist];
    if (!local) {
        local = [db songWithTitle:song.title artist:song.artist];
    }
    if (local && local.hasVocal && local.hasInst) {
        return KTVOnlineCardStateInLibrary;
    }
    for (DownloadItem *item in [[DownloadManager sharedManager] items]) {
        if (item.status == DownloadItemStatusQueued || item.status == DownloadItemStatusDownloading || item.status == DownloadItemStatusPaused) {
            BOOL titleSame = [[item.song cleanTitle] isEqualToString:clean];
            BOOL artistSame = [item.song.artist isEqualToString:song.artist] || song.artist.length == 0 || item.song.artist.length == 0;
            if (titleSame && artistSame) {
                return KTVOnlineCardStateDownloading;
            }
        }
    }
    return KTVOnlineCardStateIdle;
}

#pragma mark - UICollectionViewDataSource

- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView {
    NSInteger sections = 0;
    if ([self showsLocalSection]) {
        sections++;
    }
    if ([self showsOnlineSection]) {
        sections++;
    }
    return sections;
}

- (BOOL)isOnlineSection:(NSInteger)section {
    if ([self showsLocalSection]) {
        return section == 1;
    }
    return section == 0;
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    if ([self isOnlineSection:section]) {
        return (NSInteger)self.onlineSongs.count;
    }
    return (NSInteger)self.localSongs.count;
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    if ([self isOnlineSection:indexPath.section]) {
        KTVOnlineCardCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:kOnlineCellId forIndexPath:indexPath];
        if (indexPath.item < (NSInteger)self.onlineSongs.count) {
            OnlineSong *song = self.onlineSongs[(NSUInteger)indexPath.item];
            [cell configureWithSong:song state:[self onlineStateForSong:song]];
            __weak typeof(self) weakSelf = self;
            cell.onDownloadTap = ^{
                [weakSelf downloadPairForOnlineSong:song];
            };
        }
        return cell;
    }
    KTVSongCardCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:kLocalCellId forIndexPath:indexPath];
    if (indexPath.item < (NSInteger)self.localSongs.count) {
        Song *song = self.localSongs[(NSUInteger)indexPath.item];
        BOOL corrupt = [[CacheManager sharedManager] isSongCorrupted:song.songId];
        [cell configureWithSong:song corrupt:corrupt];
        __weak typeof(self) weakSelf = self;
        cell.onActionTap = ^{
            [weakSelf handleLocalActionForSong:song];
        };
        cell.onDeleteRequest = ^{
            [weakSelf confirmDeleteSong:song];
        };
    }
    return cell;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)collectionView viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)indexPath {
    KTVSectionHeaderView *header = [collectionView dequeueReusableSupplementaryViewOfKind:kind withReuseIdentifier:kHeaderId forIndexPath:indexPath];
    if ([self isOnlineSection:indexPath.section]) {
        header.titleLabel.textColor = [UIColor colorWithRed:0.44 green:0.69 blue:1.0 alpha:1.0];
        header.titleLabel.text = [NSString stringWithFormat:@"在线云曲库（酷狗MV视频） · %@", self.onlineStatus.length > 0 ? self.onlineStatus : @"输入歌名后自动搜索"];
    } else {
        header.titleLabel.textColor = [UIColor colorWithRed:0.88 green:0.90 blue:0.96 alpha:1.0];
        NSString *title = self.searchKeyword.length > 0
            ? [NSString stringWithFormat:@"本地曲库 · 找到 %lu 首", (unsigned long)self.localSongs.count]
            : [NSString stringWithFormat:@"本地曲库 · 共 %lu 首", (unsigned long)self.localSongs.count];
        if (self.artistFilter.length > 0) {
            title = [title stringByAppendingFormat:@" · 歌手：%@", self.artistFilter];
        }
        if (self.pinyinLetter.length > 0) {
            title = [title stringByAppendingFormat:@" · 拼音 %@", self.pinyinLetter];
        }
        title = [title stringByAppendingString:@"（点卡片点歌，可选本机/投屏；长按删除）"];
        header.titleLabel.text = title;
    }
    return header;
}

#pragma mark - UICollectionViewDelegateFlowLayout

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)collectionViewLayout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGFloat available = collectionView.bounds.size.width - 18.0 * 2.0 - 12.0 * 2.0;
    CGFloat itemWidth = floor(available / 3.0);
    CGFloat itemHeight = [self isOnlineSection:indexPath.section] ? [KTVOnlineCardCell cardHeight] : [KTVSongCardCell cardHeight];
    return CGSizeMake(itemWidth, itemHeight);
}

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)collectionViewLayout referenceSizeForHeaderInSection:(NSInteger)section {
    return CGSizeMake(collectionView.bounds.size.width, 34.0);
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    if ([self isOnlineSection:indexPath.section]) {
        if (indexPath.item < (NSInteger)self.onlineSongs.count) {
            [self downloadPairForOnlineSong:self.onlineSongs[(NSUInteger)indexPath.item]];
        }
        return;
    }
    if (indexPath.item >= (NSInteger)self.localSongs.count) {
        return;
    }
    Song *song = self.localSongs[(NSUInteger)indexPath.item];
    if ([[CacheManager sharedManager] isSongCorrupted:song.songId]) {
        [self showCorruptedAlertForSong:song];
        return;
    }
    [self addSongToQueue:song];
}

- (void)refreshVisibleCells {
    for (NSIndexPath *indexPath in [self.collectionView indexPathsForVisibleItems]) {
        if (![self isOnlineSection:indexPath.section]) {
            continue;
        }
        KTVOnlineCardCell *cell = (KTVOnlineCardCell *)[self.collectionView cellForItemAtIndexPath:indexPath];
        if (![cell isKindOfClass:[KTVOnlineCardCell class]] || indexPath.item >= (NSInteger)self.onlineSongs.count) {
            continue;
        }
        OnlineSong *song = self.onlineSongs[(NSUInteger)indexPath.item];
        [cell configureWithSong:song state:[self onlineStateForSong:song]];
        __weak typeof(self) weakSelf = self;
        cell.onDownloadTap = ^{
            [weakSelf downloadPairForOnlineSong:song];
        };
    }
}

#pragma mark - Local song actions

- (void)handleLocalActionForSong:(Song *)song {
    if ([[CacheManager sharedManager] isSongCorrupted:song.songId]) {
        [self showCorruptedAlertForSong:song];
        return;
    }
    if (song.hasVocal && song.hasInst) {
        [self addSongToQueue:song];
        return;
    }
    [self showToast:[NSString stringWithFormat:@"正在搜索「%@」%@…", song.displayTitle, song.hasVocal ? @"伴唱视频" : @"原唱视频"]];
    __weak typeof(self) weakSelf = self;
    [[SongPairDownloader sharedDownloader] downloadMissingPartsForSong:song completion:^(NSUInteger queuedCount, NSString *message) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        [strongSelf showToast:message];
        [strongSelf reloadFromDB];
    }];
}

- (void)downloadPairForOnlineSong:(OnlineSong *)song {
    if ([CacheManager isLowSpace]) {
        NSString *msg = [NSString stringWithFormat:@"设备剩余空间不足 500MB（当前剩余 %@），继续下载原唱+伴唱两个视频可能影响投屏与系统运行。", [NetworkUtils formatBytes:[CacheManager freeSpaceBytes]]];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"存储空间不足" message:msg preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"继续下载" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [weakSelf startPairDownloadForOnlineSong:song];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    [self startPairDownloadForOnlineSong:song];
}

- (void)startPairDownloadForOnlineSong:(OnlineSong *)song {
    NSString *title = [song cleanTitle];
    [self showToast:[NSString stringWithFormat:@"正在下载并点歌：%@", title]];
    __weak typeof(self) weakSelf = self;
    [[KTVQueueManager sharedManager] orderOnlineSong:song completion:^(NSUInteger queuedCount, NSString *message) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        if (message.length > 0) {
            [strongSelf showToast:message];
        }
        [strongSelf refreshVisibleCells];
    }];
}

- (void)showToast:(NSString *)message {
    if (message.length == 0) {
        return;
    }
    self.toastGeneration++;
    NSInteger gen = self.toastGeneration;
    self.toastLabel.text = message;
    self.toastLabel.hidden = NO;
    [self layoutToast];
    [self.view bringSubviewToFront:self.toastLabel];
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(4.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        typeof(self) strongSelf = weakSelf;
        if (strongSelf && strongSelf.toastGeneration == gen) {
            strongSelf.toastLabel.hidden = YES;
        }
    });
}

#pragma mark - Scan & delete

- (void)scanTapped {
    if (self.scanning) {
        return;
    }
    self.scanning = YES;
    self.scanButton.title = @"扫描中…";
    self.scanButton.enabled = NO;
    __weak typeof(self) weakSelf = self;
    [[LibraryScanner sharedScanner] scanAsyncWithCompletion:^(NSInteger imported, NSInteger updated) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        strongSelf.scanning = NO;
        strongSelf.scanButton.title = @"扫描";
        strongSelf.scanButton.enabled = YES;
        [strongSelf reloadFromDB];
        NSString *message = (imported == 0 && updated == 0)
            ? @"扫描完成，没有发现新文件。"
            : [NSString stringWithFormat:@"扫描完成：新增 %ld 首，更新 %ld 首。", (long)imported, (long)updated];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"扫描完成" message:message preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [strongSelf presentViewController:alert animated:YES completion:nil];
    }];
}

- (void)confirmDeleteSong:(Song *)song {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除歌曲"
                                                                   message:[NSString stringWithFormat:@"确定删除「%@ - %@」吗？本地文件（原唱/伴唱/歌词/封面）也会一起删除。", song.displayTitle, song.displayArtist]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [[LibraryScanner sharedScanner] deleteSong:song];
        [weakSelf reloadFromDB];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showCorruptedAlertForSong:(Song *)song {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"文件已损坏"
                                                                   message:@"该歌曲文件校验失败（MD5 不匹配），请重新下载或删除。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak typeof(self) weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"删除歌曲" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [[LibraryScanner sharedScanner] deleteSong:song];
        [weakSelf reloadFromDB];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 点歌（加入已点队列）

/// 点歌：加入「已点」列表（不是直接播放）；队列为空时自动开始播放第一首
- (void)addSongToQueue:(Song *)song {
    KTVQueueManager *queue = [KTVQueueManager sharedManager];
    if (queue.queuedCount >= 50) {
        [self showToast:@"已点列表最多 50 首，请先切歌或删除"];
        return;
    }
    [queue addLocalSong:song];
    NSString *suffix = (queue.currentItem != nil) ? @"" : @" · 即将开始播放";
    [self showToast:[NSString stringWithFormat:@"已加入已点：%@ - %@\n当前已点 %lu 首%@",
                     song.displayTitle, song.displayArtist, (unsigned long)queue.queuedCount, suffix]];
    [self refreshVisibleCells];
}

@end
