//
//  LibraryViewController.m
//  KaraokeCast
//

#import "LibraryViewController.h"
#import "SongCell.h"
#import "ArtistListViewController.h"
#import "CastDeviceViewController.h"
#import "NowPlayingViewController.h"
#import "MiniPlayerView.h"
#import "CacheManager.h"
#import "DatabaseManager.h"
#import "LibraryScanner.h"
#import "SearchEngine.h"
#import "DLNAManager.h"

typedef NS_ENUM(NSInteger, LibraryScope) {
    LibraryScopeAll = 0,
    LibraryScopeRecent = 1,
    LibraryScopeFrequent = 2,
};

@interface LibraryViewController () <UISearchBarDelegate>
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UISegmentedControl *scopeControl;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIBarButtonItem *artistButton;
@property (nonatomic, strong) UIBarButtonItem *scanButton;
@property (nonatomic, strong) NSArray<Song *> *songs;
@property (nonatomic, copy) NSString *artistFilter;
@property (nonatomic, strong) NSTimer *searchTimer;
@property (nonatomic, assign) BOOL scanning;
@end

@implementation LibraryViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStylePlain];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"曲库";
    self.songs = @[];
    self.artistFilter = @"";

    self.artistButton = [[UIBarButtonItem alloc] initWithTitle:@"歌手" style:UIBarButtonItemStylePlain target:self action:@selector(artistButtonTapped)];
    self.scanButton = [[UIBarButtonItem alloc] initWithTitle:@"扫描" style:UIBarButtonItemStylePlain target:self action:@selector(scanTapped)];
    self.navigationItem.rightBarButtonItems = @[self.scanButton, self.artistButton];

    [self.tableView registerClass:[SongCell class] forCellReuseIdentifier:@"SongCell"];
    self.tableView.rowHeight = [SongCell cellHeight];
    self.tableView.separatorInset = UIEdgeInsetsMake(0, 84, 0, 0);
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.contentInset = UIEdgeInsetsMake(0, 0, kMiniPlayerHeight, 0);
    self.tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, kMiniPlayerHeight, 0);

    // 顶部：搜索框 + 范围切换（需求文档 4.2.4）
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 104)];
    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, header.bounds.size.width, 56)];
    self.searchBar.delegate = self;
    self.searchBar.placeholder = @"搜索歌名 / 歌手 / 拼音首字母（如 zjl）";
    self.searchBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:self.searchBar];

    self.scopeControl = [[UISegmentedControl alloc] initWithItems:@[@"全部", @"最近播放", @"最常播放"]];
    self.scopeControl.frame = CGRectMake(16, 60, header.bounds.size.width - 32, 34);
    self.scopeControl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.scopeControl.selectedSegmentIndex = LibraryScopeAll;
    [self.scopeControl addTarget:self action:@selector(scopeChanged) forControlEvents:UIControlEventValueChanged];
    [header addSubview:self.scopeControl];
    self.tableView.tableHeaderView = header;

    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.font = [UIFont systemFontOfSize:16.0];
    self.emptyLabel.textColor = [UIColor grayColor];
    self.tableView.backgroundView = self.emptyLabel;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(libraryDidChange:)
                                                 name:LibraryDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [self.searchTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadFromDB];
}

#pragma mark - Data

- (void)libraryDidChange:(NSNotification *)note {
    [self reloadFromDB];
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

- (void)reloadFromDB {
    NSString *keyword = [self.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    DatabaseManager *db = [DatabaseManager sharedManager];
    NSArray<Song *> *result = @[];
    LibraryScope scope = (LibraryScope)self.scopeControl.selectedSegmentIndex;

    if (keyword.length > 0) {
        // 三种输入方式同时匹配，结果合并去重（模块二）
        result = [[SearchEngine sharedEngine] searchKeyword:keyword limit:100];
        if (self.artistFilter.length > 0) {
            NSMutableArray *filtered = [NSMutableArray array];
            for (Song *song in result) {
                if ([song.artist isEqualToString:self.artistFilter]) {
                    [filtered addObject:song];
                }
            }
            result = filtered;
        }
    } else if (self.artistFilter.length > 0) {
        NSArray<Song *> *byArtist = [db songsByArtist:self.artistFilter];
        if (scope == LibraryScopeRecent) {
            result = [self recentSongsFrom:byArtist];
        } else if (scope == LibraryScopeFrequent) {
            result = [self frequentSongsFrom:byArtist];
        } else {
            result = byArtist;
        }
    } else {
        if (scope == LibraryScopeRecent) {
            result = [db recentSongsWithLimit:100];
        } else if (scope == LibraryScopeFrequent) {
            result = [db frequentSongsWithLimit:100];
        } else {
            result = [db allSongs];
        }
    }

    self.songs = result;
    [self.tableView reloadData];
    [self updateEmptyStateWithKeyword:keyword scope:scope];
    [self updateArtistButton];
}

- (void)updateEmptyStateWithKeyword:(NSString *)keyword scope:(LibraryScope)scope {
    if (self.songs.count > 0) {
        self.emptyLabel.text = @"";
        return;
    }
    NSString *text = nil;
    if (keyword.length > 0) {
        text = [NSString stringWithFormat:@"没有找到「%@」相关的歌曲\n\n可尝试拼音首字母（如 zjl）、歌手名，或到「在线」搜索下载", keyword];
    } else if (self.artistFilter.length > 0) {
        text = [NSString stringWithFormat:@"歌手「%@」在当前筛选下暂无歌曲", self.artistFilter];
    } else if (scope == LibraryScopeRecent) {
        text = @"还没有播放记录\n\n投屏播放过的歌曲会出现在这里";
    } else if (scope == LibraryScopeFrequent) {
        text = @"还没有播放记录\n\n播放次数最多的歌曲会出现在这里";
    } else {
        text = @"曲库还是空的\n\n① 用 iTunes / Finder 文件共享（或爱思助手）把文件放入 App 的 Documents 目录：\n   vocal/ 放原唱，inst/ 放伴奏，lrc/ 放歌词，covers/ 放封面\n   同名文件自动配对：晴天.mp4（inst）+ 晴天.mp4（vocal），或 晴天_vocal.mp4 + 晴天_inst.mp4\n\n② 或到「在线」搜索下载 MV / 伴奏\n\n完成后点右上角「扫描」";
    }
    self.emptyLabel.text = text;
}

- (void)updateArtistButton {
    if (self.artistFilter.length == 0) {
        self.artistButton.title = @"歌手";
        return;
    }
    NSString *name = self.artistFilter;
    if (name.length > 5) {
        name = [[name substringToIndex:5] stringByAppendingString:@"…"];
    }
    self.artistButton.title = name;
}

#pragma mark - Search bar

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    // 输入防抖 300ms（需求文档 4.2.4）
    [self.searchTimer invalidate];
    __weak typeof(self) weakSelf = self;
    self.searchTimer = [NSTimer scheduledTimerWithTimeInterval:0.3 repeats:NO block:^(NSTimer *timer) {
        [weakSelf reloadFromDB];
    }];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [self.searchTimer invalidate];
    [searchBar resignFirstResponder];
    searchBar.showsCancelButton = (searchBar.text.length > 0);
    [self reloadFromDB];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
    [self.searchTimer invalidate];
    searchBar.text = @"";
    searchBar.showsCancelButton = NO;
    [searchBar resignFirstResponder];
    [self reloadFromDB];
}

- (void)searchBarTextDidBeginEditing:(UISearchBar *)searchBar {
    searchBar.showsCancelButton = YES;
}

- (void)scopeChanged {
    [self.searchBar resignFirstResponder];
    [self reloadFromDB];
}

#pragma mark - Navigation actions

- (void)artistButtonTapped {
    ArtistListViewController *vc = [[ArtistListViewController alloc] init];
    vc.selectedArtist = self.artistFilter ?: @"";
    __weak typeof(self) weakSelf = self;
    vc.onSelect = ^(NSString *artist) {
        weakSelf.artistFilter = artist ?: @"";
        [weakSelf reloadFromDB];
    };
    [self.navigationController pushViewController:vc animated:YES];
}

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

#pragma mark - Table view

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.songs.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    SongCell *cell = [tableView dequeueReusableCellWithIdentifier:@"SongCell" forIndexPath:indexPath];
    [cell configureWithSong:self.songs[(NSUInteger)indexPath.row]];
    return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return [SongCell cellHeight];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.songs.count) {
        return;
    }
    Song *song = self.songs[(NSUInteger)indexPath.row];
    if ([[CacheManager sharedManager] isSongCorrupted:song.songId]) {
        [self showCorruptedAlertForSong:song];
        return;
    }
    [self castSong:song];
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.songs.count) {
        return nil;
    }
    Song *song = self.songs[(NSUInteger)indexPath.row];
    __weak typeof(self) weakSelf = self;
    UIContextualAction *deleteAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive
                                                                               title:@"删除"
                                                                             handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [weakSelf confirmDeleteSong:song completion:completionHandler];
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[deleteAction]];
}

- (void)confirmDeleteSong:(Song *)song completion:(void (^)(BOOL))completion {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"删除歌曲"
                                                                   message:[NSString stringWithFormat:@"确定删除「%@ - %@」吗？本地文件（原唱/伴奏/歌词/封面）也会一起删除。", song.displayTitle, song.displayArtist]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:^(UIAlertAction *a) {
        if (completion) completion(NO);
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [[LibraryScanner sharedScanner] deleteSong:song];
        if (completion) completion(YES);
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

#pragma mark - Casting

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

- (void)castSong:(Song *)song {
    DLNAManager *dlna = [DLNAManager sharedManager];
    if (!dlna.currentDevice) {
        [self presentDevicePickerForSong:song];
        return;
    }
    NowPlayingViewController *nowPlaying = [[NowPlayingViewController alloc] init];
    nowPlaying.initialSong = song;
    [self.navigationController pushViewController:nowPlaying animated:YES];
    // 默认音轨：有伴奏用伴奏，否则原唱
    [nowPlaying castKind:[song defaultKind]];
}

- (void)presentDevicePickerForSong:(Song *)song {
    CastDeviceViewController *picker = [[CastDeviceViewController alloc] init];
    picker.showsCancelButton = YES;
    __weak typeof(self) weakSelf = self;
    picker.onSelect = ^(DLNADevice *device) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        [[DLNAManager sharedManager] selectDevice:device];
        [strongSelf dismissViewControllerAnimated:YES completion:^{
            [strongSelf castSong:song];
        }];
    };
    picker.onCancel = ^{
        [weakSelf dismissViewControllerAnimated:YES completion:nil];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:picker];
    nav.modalPresentationStyle = UIModalPresentationFormSheet;
    [self presentViewController:nav animated:YES completion:nil];
}

@end
