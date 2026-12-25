//
//  APISourceListViewController.m
//  KaraokeCast
//

#import "APISourceListViewController.h"
#import "APISourceEditViewController.h"
#import "APISourceManager.h"

@interface APISourceListViewController ()
@property (nonatomic, strong) NSMutableArray<APISource *> *sources;
@end

@implementation APISourceListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"API 源管理";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(addTapped)];
    self.tableView.rowHeight = 64.0;
    self.tableView.editing = YES;                // 常驻编辑态：左侧删除、右侧拖拽排序
    self.tableView.allowsSelectionDuringEditing = YES;
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
    [self reloadSources];
}

- (void)reloadSources {
    self.sources = [[[APISourceManager sharedManager] sources] mutableCopy];
    [self.tableView reloadData];
}

#pragma mark - Table view

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.sources.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @"搜索时按列表顺序依次尝试已启用的源，第一个成功的源返回结果；视频模式只使用视频源，音频模式只使用音频源。\n\n点击一行可编辑；左侧红色按钮删除；按住右侧手柄拖拽排序。\n解析器类型：酷狗MV（视频）、酷我音乐（音频）、网易云音乐（音频）。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    APISource *source = self.sources[(NSUInteger)indexPath.row];
    cell.textLabel.text = source.name.length > 0 ? source.name : @"未命名源";
    cell.textLabel.font = [UIFont boldSystemFontOfSize:16.0];
    cell.textLabel.textColor = source.enabled ? [UIColor blackColor] : [UIColor grayColor];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@", source.typeDisplayName, source.video ? @"视频源" : @"音频源", source.enabled ? @"已启用" : @"已停用"];
    cell.detailTextLabel.textColor = [UIColor grayColor];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
    return UITableViewCellEditingStyleDelete;
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
    return YES;
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)sourceIndexPath toIndexPath:(NSIndexPath *)destinationIndexPath {
    if (sourceIndexPath.row == destinationIndexPath.row) {
        return;
    }
    APISource *item = self.sources[(NSUInteger)sourceIndexPath.row];
    [self.sources removeObjectAtIndex:(NSUInteger)sourceIndexPath.row];
    [self.sources insertObject:item atIndex:(NSUInteger)destinationIndexPath.row];
    [[APISourceManager sharedManager] saveSources:self.sources];
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle == UITableViewCellEditingStyleDelete && indexPath.row < (NSInteger)self.sources.count) {
        [self.sources removeObjectAtIndex:(NSUInteger)indexPath.row];
        [[APISourceManager sharedManager] saveSources:self.sources];
        [tableView deleteRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationAutomatic];
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.sources.count) {
        return;
    }
    [self openEditorForSource:self.sources[(NSUInteger)indexPath.row]];
}

#pragma mark - Actions

- (void)addTapped {
    [self openEditorForSource:nil];
}

- (void)openEditorForSource:(APISource *)source {
    APISourceEditViewController *editor = [[APISourceEditViewController alloc] initWithSource:source];
    __weak typeof(self) weakSelf = self;
    editor.onSave = ^(APISource *saved) {
        [weakSelf reloadSources];
    };
    [self.navigationController pushViewController:editor animated:YES];
}

@end
