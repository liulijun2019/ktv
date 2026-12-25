//
//  OnlineSearchViewController.m
//  KaraokeCast
//

#import "OnlineSearchViewController.h"
#import "OnlineSongCell.h"
#import "MiniPlayerView.h"
#import "APISourceManager.h"
#import "CacheManager.h"
#import "DatabaseManager.h"
#import "DownloadManager.h"
#import "OnlineSearchService.h"
#import "NetworkUtils.h"

@interface OnlineSearchViewController () <UISearchBarDelegate>
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UISegmentedControl *modeControl;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray<OnlineSong *> *results;
@property (nonatomic, assign) BOOL videoOnly;
@property (nonatomic, assign) BOOL searching;
@end

@implementation OnlineSearchViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStylePlain];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"在线";
    self.view.backgroundColor = [UIColor colorWithRed:0.035 green:0.05 blue:0.10 alpha:1.0];
    self.tableView.backgroundColor = [UIColor colorWithRed:0.035 green:0.05 blue:0.10 alpha:1.0];
    self.tableView.separatorColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    self.results = @[];
    self.videoOnly = YES; // 默认视频模式（电视投屏以 MV / KTV 视频为主）

    [self.tableView registerClass:[OnlineSongCell class] forCellReuseIdentifier:@"OnlineSongCell"];
    self.tableView.rowHeight = [OnlineSongCell cellHeight];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.contentInset = UIEdgeInsetsMake(0, 0, 74.0, 0);
    self.tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, 74.0, 0);

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 132)];
    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, header.bounds.size.width, 56)];
    self.searchBar.delegate = self;
    self.searchBar.placeholder = @"搜索在线视频 / 伴奏，如：晴天 KTV伴奏";
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.barStyle = UIBarStyleBlack;
    self.searchBar.tintColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0];
    self.searchBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:self.searchBar];

    self.modeControl = [[UISegmentedControl alloc] initWithItems:@[@"视频（MV / KTV）", @"音频（原唱 / 伴奏）"]];
    self.modeControl.frame = CGRectMake(16, 60, header.bounds.size.width - 32, 34);
    self.modeControl.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.modeControl.selectedSegmentIndex = 0;
    [self.modeControl addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
    [header addSubview:self.modeControl];

    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 98, header.bounds.size.width - 32, 28)];
    self.statusLabel.font = [UIFont systemFontOfSize:13.0];
    self.statusLabel.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
    self.statusLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    self.statusLabel.numberOfLines = 1;
    self.statusLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [header addSubview:self.statusLabel];
    self.tableView.tableHeaderView = header;

    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.font = [UIFont systemFontOfSize:15.0];
    self.emptyLabel.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
    self.emptyLabel.text = @"输入关键词后点键盘「搜索」\n\n· 视频模式：酷狗 MV（含 KTV 伴奏视频），下载 mp4 / mkv\n· 音频模式：酷我 / 网易云（含 KTV 版伴奏、纯音乐）\n· 标题带「伴奏 / KTV / 纯音乐」的结果下载到 inst/（伴奏），其余下载到 vocal/（原唱）\n· 同名原唱 + 伴奏自动配对成一首歌，下载后自动拉取歌词与封面";
    self.tableView.backgroundView = self.emptyLabel;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(downloadDidUpdate:)
                                                 name:DownloadManagerDidUpdateNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [[OnlineSearchService sharedService] cancelCurrentSearch];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self refreshVisibleCells];
}

#pragma mark - Search

- (void)modeChanged {
    self.videoOnly = (self.modeControl.selectedSegmentIndex == 0);
    NSString *keyword = [self.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (keyword.length > 0) {
        [self startSearch];
    }
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    searchBar.showsCancelButton = (searchBar.text.length > 0);
    [self startSearch];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
    searchBar.text = @"";
    searchBar.showsCancelButton = NO;
    [searchBar resignFirstResponder];
    [[OnlineSearchService sharedService] cancelCurrentSearch];
    self.searching = NO;
    self.results = @[];
    self.statusLabel.text = @"";
    [self showDefaultEmptyText];
    [self.tableView reloadData];
}

- (void)searchBarTextDidBeginEditing:(UISearchBar *)searchBar {
    searchBar.showsCancelButton = YES;
}

- (void)showDefaultEmptyText {
    self.emptyLabel.text = @"输入关键词后点键盘「搜索」\n\n· 视频模式：酷狗 MV（含 KTV 伴奏视频），下载 mp4 / mkv\n· 音频模式：酷我 / 网易云（含 KTV 版伴奏、纯音乐）\n· 标题带「伴奏 / KTV / 纯音乐」的结果下载到 inst/（伴奏），其余下载到 vocal/（原唱）\n· 同名原唱 + 伴奏自动配对成一首歌，下载后自动拉取歌词与封面";
}

- (void)startSearch {
    NSString *keyword = [self.searchBar.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (keyword.length == 0) {
        return;
    }
    self.searching = YES;
    self.results = @[];
    self.statusLabel.text = @"正在搜索…";
    self.emptyLabel.text = @"正在搜索…";
    [self.tableView reloadData];

    __weak typeof(self) weakSelf = self;
    [[OnlineSearchService sharedService] searchKeyword:keyword videoOnly:self.videoOnly count:20 completion:^(NSArray<OnlineSong *> *songs, APISource *source, NSError *error) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        strongSelf.searching = NO;
        if (error) {
            strongSelf.results = @[];
            strongSelf.statusLabel.text = error.localizedDescription;
            strongSelf.emptyLabel.text = [NSString stringWithFormat:@"%@\n\n可到「设置 → API 源管理」检查接口地址与启用状态，或改用本地导入（iTunes 文件共享）", error.localizedDescription];
            [strongSelf.tableView reloadData];
            return;
        }
        if (songs.count == 0) {
            strongSelf.results = @[];
            strongSelf.statusLabel.text = [NSString stringWithFormat:@"来源：%@ · 无结果", source.name ?: @""];
            strongSelf.emptyLabel.text = @"未找到相关歌曲\n\n换个关键词试试：如「晴天」「周杰伦 晴天」「晴天 KTV伴奏」\n或切换到另一种模式（视频 / 音频）";
            [strongSelf.tableView reloadData];
            return;
        }
        strongSelf.results = songs;
        strongSelf.statusLabel.text = [NSString stringWithFormat:@"来源：%@ · 共 %lu 条 · 按设置中的源顺序优先", source.name ?: @"", (unsigned long)songs.count];
        strongSelf.emptyLabel.text = @"";
        [strongSelf.tableView reloadData];
    }];
}

#pragma mark - Table view

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.results.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    OnlineSongCell *cell = [tableView dequeueReusableCellWithIdentifier:@"OnlineSongCell" forIndexPath:indexPath];
    [self configureCell:cell atIndexPath:indexPath];
    return cell;
}

- (void)configureCell:(OnlineSongCell *)cell atIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.results.count) {
        return;
    }
    OnlineSong *song = self.results[(NSUInteger)indexPath.row];
    DownloadItem *item = [[DownloadManager sharedManager] itemForSong:song];
    BOOL inLibrary = NO;
    if (!item || item.status == DownloadItemStatusCompleted) {
        DatabaseManager *db = [DatabaseManager sharedManager];
        Song *local = [db songWithTitle:song.cleanTitle artist:song.artist];
        if (!local) {
            local = [db songWithTitle:song.title artist:song.artist];
        }
        if (local) {
            SongFileKind kind = [song isAccompaniment] ? SongFileKindInst : SongFileKindVocal;
            inLibrary = [local hasFileForKind:kind];
        }
    }
    [cell configureWithSong:song downloadItem:item alreadyInLibrary:inLibrary];
    __weak typeof(self) weakSelf = self;
    cell.onDownloadTap = ^{
        [weakSelf handleDownloadTapForSong:song];
    };
}

- (void)refreshVisibleCells {
    for (NSIndexPath *indexPath in [self.tableView indexPathsForVisibleRows]) {
        OnlineSongCell *cell = (OnlineSongCell *)[self.tableView cellForRowAtIndexPath:indexPath];
        if ([cell isKindOfClass:[OnlineSongCell class]]) {
            [self configureCell:cell atIndexPath:indexPath];
        }
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row < (NSInteger)self.results.count) {
        [self handleDownloadTapForSong:self.results[(NSUInteger)indexPath.row]];
    }
}

- (void)downloadDidUpdate:(NSNotification *)note {
    [self refreshVisibleCells];
}

#pragma mark - Download actions

- (void)handleDownloadTapForSong:(OnlineSong *)song {
    DownloadManager *dm = [DownloadManager sharedManager];
    DownloadItem *item = [dm itemForSong:song];
    if (item) {
        if (item.status == DownloadItemStatusPaused || item.status == DownloadItemStatusFailed) {
            [dm resumeItem:item];
            [self refreshVisibleCells];
        }
        return;
    }
    APISource *source = [[APISourceManager sharedManager] sourceWithId:song.sourceId];
    if (!source) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"无法下载" message:@"该结果所属的 API 源已被删除或停用，请重新搜索。" preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    if ([CacheManager isLowSpace]) {
        NSString *msg = [NSString stringWithFormat:@"设备剩余空间不足 500MB（当前剩余 %@），继续下载可能影响投屏与系统运行。", [NetworkUtils formatBytes:[CacheManager freeSpaceBytes]]];
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"存储空间不足" message:msg preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
        __weak typeof(self) weakSelf = self;
        [alert addAction:[UIAlertAction actionWithTitle:@"继续下载" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
            [[DownloadManager sharedManager] enqueueSong:song source:source];
            [weakSelf refreshVisibleCells];
        }]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }
    [dm enqueueSong:song source:source];
    [self refreshVisibleCells];
}

@end
