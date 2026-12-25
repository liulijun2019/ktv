//
//  DownloadListViewController.m
//  KaraokeCast
//

#import "DownloadListViewController.h"
#import "DownloadCell.h"
#import "MiniPlayerView.h"
#import "DownloadManager.h"

@interface DownloadListViewController ()
@property (nonatomic, strong) NSArray<DownloadItem *> *items;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIBarButtonItem *toggleAllButton;
@property (nonatomic, strong) UIBarButtonItem *clearButton;
@end

@implementation DownloadListViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStylePlain];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"下载";
    self.view.backgroundColor = [UIColor colorWithRed:0.035 green:0.05 blue:0.10 alpha:1.0];
    self.tableView.backgroundColor = [UIColor colorWithRed:0.035 green:0.05 blue:0.10 alpha:1.0];
    self.tableView.separatorColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    self.items = @[];

    self.toggleAllButton = [[UIBarButtonItem alloc] initWithTitle:@"全部暂停" style:UIBarButtonItemStylePlain target:self action:@selector(toggleAllTapped)];
    self.clearButton = [[UIBarButtonItem alloc] initWithTitle:@"清空已完成" style:UIBarButtonItemStylePlain target:self action:@selector(clearCompletedTapped)];
    self.navigationItem.rightBarButtonItems = @[self.clearButton, self.toggleAllButton];

    [self.tableView registerClass:[DownloadCell class] forCellReuseIdentifier:@"DownloadCell"];
    self.tableView.rowHeight = [DownloadCell cellHeight];
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tableView.contentInset = UIEdgeInsetsMake(0, 0, 74.0, 0);
    self.tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, 74.0, 0);

    self.emptyLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.emptyLabel.numberOfLines = 0;
    self.emptyLabel.textAlignment = NSTextAlignmentCenter;
    self.emptyLabel.font = [UIFont systemFontOfSize:16.0];
    self.emptyLabel.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
    self.emptyLabel.text = @"暂无下载任务\n\n到「在线」搜索 MV 视频或伴奏音频，点「下载」即可加入队列\n\n· 最多同时下载 2 个任务\n· 支持全部暂停 / 全部继续 / 断点续传\n· App 退出或被杀后重启会恢复未完成的下载\n· 下载完成自动校验 MD5、入库、抓取歌词与封面";
    self.tableView.backgroundView = self.emptyLabel;

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(downloadDidUpdate:)
                                                 name:DownloadManagerDidUpdateNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadAll];
}

#pragma mark - Data

- (void)reloadAll {
    self.items = [[DownloadManager sharedManager] items];
    [self.tableView reloadData];
    [self updateEmptyState];
    [self updateNavButtons];
}

- (void)updateEmptyState {
    self.emptyLabel.hidden = (self.items.count > 0);
    self.tableView.separatorStyle = self.items.count > 0 ? UITableViewCellSeparatorStyleSingleLine : UITableViewCellSeparatorStyleNone;
}

- (void)updateNavButtons {
    BOOL hasActiveOrQueued = NO;
    BOOL hasCompleted = NO;
    for (DownloadItem *item in self.items) {
        if (item.status == DownloadItemStatusDownloading || item.status == DownloadItemStatusQueued) {
            hasActiveOrQueued = YES;
        }
        if (item.status == DownloadItemStatusCompleted) {
            hasCompleted = YES;
        }
    }
    self.toggleAllButton.title = hasActiveOrQueued ? @"全部暂停" : @"全部继续";
    self.toggleAllButton.enabled = (self.items.count > 0);
    self.clearButton.enabled = hasCompleted;
}

- (void)downloadDidUpdate:(NSNotification *)note {
    NSArray<DownloadItem *> *items = [[DownloadManager sharedManager] items];
    self.items = items;
    id obj = note.object;
    if ([obj isKindOfClass:[NSString class]]) {
        NSString *itemId = obj;
        NSInteger row = NSNotFound;
        for (NSInteger i = 0; i < (NSInteger)items.count; i++) {
            if ([items[(NSUInteger)i].itemId isEqualToString:itemId]) {
                row = i;
                break;
            }
        }
        if (row != NSNotFound) {
            NSIndexPath *indexPath = [NSIndexPath indexPathForRow:row inSection:0];
            if ([[self.tableView indexPathsForVisibleRows] containsObject:indexPath]) {
                DownloadCell *cell = (DownloadCell *)[self.tableView cellForRowAtIndexPath:indexPath];
                if ([cell isKindOfClass:[DownloadCell class]]) {
                    [cell configureWithItem:items[(NSUInteger)row]];
                }
            }
            [self updateNavButtons];
            return;
        }
    }
    [self.tableView reloadData];
    [self updateEmptyState];
    [self updateNavButtons];
}

#pragma mark - Table view

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.items.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    DownloadCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DownloadCell" forIndexPath:indexPath];
    DownloadItem *item = self.items[(NSUInteger)indexPath.row];
    [cell configureWithItem:item];
    __weak typeof(self) weakSelf = self;
    cell.onActionTap = ^{
        [weakSelf handleActionForItemId:item.itemId];
    };
    return cell;
}

- (UISwipeActionsConfiguration *)tableView:(UITableView *)tableView trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.row >= (NSInteger)self.items.count) {
        return nil;
    }
    NSString *itemId = self.items[(NSUInteger)indexPath.row].itemId;
    UIContextualAction *deleteAction = [UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"移除" handler:^(UIContextualAction *action, UIView *sourceView, void (^completionHandler)(BOOL)) {
        [[DownloadManager sharedManager] deleteItemById:itemId];
        completionHandler(YES);
    }];
    return [UISwipeActionsConfiguration configurationWithActions:@[deleteAction]];
}

#pragma mark - Actions

- (DownloadItem *)currentItemWithId:(NSString *)itemId {
    for (DownloadItem *item in [[DownloadManager sharedManager] items]) {
        if ([item.itemId isEqualToString:itemId]) {
            return item;
        }
    }
    return nil;
}

- (void)handleActionForItemId:(NSString *)itemId {
    DownloadItem *item = [self currentItemWithId:itemId];
    if (!item) {
        return;
    }
    DownloadManager *dm = [DownloadManager sharedManager];
    if (item.status == DownloadItemStatusDownloading || item.status == DownloadItemStatusQueued) {
        [dm pauseItem:item];
    } else if (item.status == DownloadItemStatusPaused || item.status == DownloadItemStatusFailed) {
        [dm resumeItem:item];
    }
    [self downloadDidUpdate:[NSNotification notificationWithName:DownloadManagerDidUpdateNotification object:itemId]];
}

- (void)toggleAllTapped {
    BOOL hasActiveOrQueued = NO;
    for (DownloadItem *item in self.items) {
        if (item.status == DownloadItemStatusDownloading || item.status == DownloadItemStatusQueued) {
            hasActiveOrQueued = YES;
            break;
        }
    }
    if (hasActiveOrQueued) {
        [[DownloadManager sharedManager] pauseAll];
    } else {
        [[DownloadManager sharedManager] resumeAll];
    }
}

- (void)clearCompletedTapped {
    [[DownloadManager sharedManager] clearCompleted];
}

@end
