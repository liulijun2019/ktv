//
//  SettingsViewController.m
//  KaraokeCast
//

#import "SettingsViewController.h"
#import "APISourceListViewController.h"
#import "CastDeviceViewController.h"
#import "MiniPlayerView.h"
#import "APISourceManager.h"
#import "CacheManager.h"
#import "DLNAManager.h"
#import "LibraryScanner.h"
#import "NetworkUtils.h"

typedef NS_ENUM(NSInteger, SettingsSection) {
    SettingsSectionCache = 0,
    SettingsSectionAPISources = 1,
    SettingsSectionCast = 2,
    SettingsSectionMicrophone = 3,
    SettingsSectionLibrary = 4,
    SettingsSectionAbout = 5,
};

@interface SettingsViewController ()
@property (nonatomic, assign) BOOL scanning;
@end

@implementation SettingsViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleGrouped];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"设置";
    self.view.backgroundColor = [UIColor colorWithRed:0.035 green:0.05 blue:0.10 alpha:1.0];
    self.tableView.backgroundColor = [UIColor colorWithRed:0.035 green:0.05 blue:0.10 alpha:1.0];
    self.tableView.separatorColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    self.tableView.rowHeight = 48.0;
    self.tableView.contentInset = UIEdgeInsetsMake(0, 0, 74.0, 0);
    self.tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, 74.0, 0);

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(dataDidChange:)
                                                 name:DLNAManagerStateDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(dataDidChange:)
                                                 name:APISourceManagerDidChangeNotification
                                               object:nil];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.tableView reloadData];
}

- (void)dataDidChange:(NSNotification *)note {
    if (self.isViewLoaded && self.view.window) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.tableView reloadData];
        });
    }
}

#pragma mark - Table data source

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 6;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case SettingsSectionCache: return 4;
        case SettingsSectionAPISources: return 2;
        case SettingsSectionCast: return 2;
        case SettingsSectionMicrophone: return 1;
        case SettingsSectionLibrary: return 2;
        case SettingsSectionAbout: return 1;
    }
    return 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case SettingsSectionCache: return @"缓存管理";
        case SettingsSectionAPISources: return @"在线源（API 源管理）";
        case SettingsSectionCast: return @"DLNA 投屏";
        case SettingsSectionMicrophone: return @"蓝牙话筒";
        case SettingsSectionLibrary: return @"曲库与文件导入";
        case SettingsSectionAbout: return @"关于";
    }
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    switch (section) {
        case SettingsSectionCache:
            return @"超过上限时按「最久未播放优先」自动删除在线下载的歌曲（本地导入的歌曲不会被自动删除）。剩余空间低于 500MB 时会提示。";
        case SettingsSectionAPISources:
            return @"搜索时按列表顺序依次尝试已启用的源，第一个成功的源返回结果；视频模式只使用视频源，音频模式只使用音频源。公共接口可能随时失效，可在「管理 API 源」中修改接口地址或停用。";
        case SettingsSectionCast:
            return @"电视需支持 DLNA / UPnP（MediaRenderer）并与 iPad 处于同一 Wi-Fi。投屏时由 iPad 内置 HTTP 服务提供视频流（支持 Range 拖动）。";
        case SettingsSectionLibrary:
            return @"也可用 iTunes / Finder 文件共享或爱思助手直接往 App 的 Documents 目录拖入文件。";
    }
    return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == SettingsSectionMicrophone) {
        return 76.0;
    }
    return 48.0;
}

- (UITableViewCell *)cellWithTitle:(NSString *)title detail:(NSString *)detail accessory:(UITableViewCellAccessoryType)accessory detailColor:(UIColor *)detailColor {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    cell.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    cell.textLabel.textColor = [UIColor colorWithWhite:0.93 alpha:1.0];
    cell.textLabel.text = title;
    cell.textLabel.font = [UIFont systemFontOfSize:16.0];
    cell.detailTextLabel.text = detail;
    cell.detailTextLabel.textColor = detailColor ?: [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:14.0];
    cell.accessoryType = accessory;
    return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    CacheManager *cache = [CacheManager sharedManager];
    DLNAManager *dlna = [DLNAManager sharedManager];
    switch (indexPath.section) {
        case SettingsSectionCache: {
            if (indexPath.row == 0) {
                return [self cellWithTitle:@"缓存上限" detail:[CacheManager displayNameForLimit:cache.cacheLimitBytes] accessory:UITableViewCellAccessoryDisclosureIndicator detailColor:nil];
            } else if (indexPath.row == 1) {
                return [self cellWithTitle:@"当前缓存占用" detail:[NetworkUtils formatBytes:[cache currentCacheUsageBytes]] accessory:UITableViewCellAccessoryNone detailColor:nil];
            } else if (indexPath.row == 2) {
                long long freeBytes = [CacheManager freeSpaceBytes];
                BOOL low = [CacheManager isLowSpace];
                return [self cellWithTitle:@"剩余存储空间" detail:freeBytes >= 0 ? [NetworkUtils formatBytes:freeBytes] : @"未知" accessory:UITableViewCellAccessoryNone detailColor:(low ? [UIColor redColor] : nil)];
            } else {
                return [self cellWithTitle:@"立即清理（LRU 淘汰）" detail:@"" accessory:UITableViewCellAccessoryNone detailColor:nil];
            }
        }
        case SettingsSectionAPISources: {
            if (indexPath.row == 0) {
                NSArray *sources = [[APISourceManager sharedManager] sources];
                NSInteger enabled = 0;
                for (APISource *source in sources) {
                    if (source.enabled) enabled++;
                }
                return [self cellWithTitle:@"管理 API 源" detail:[NSString stringWithFormat:@"已启用 %ld / 共 %ld", (long)enabled, (long)sources.count] accessory:UITableViewCellAccessoryDisclosureIndicator detailColor:nil];
            }
            return [self cellWithTitle:@"恢复默认 API 源" detail:@"" accessory:UITableViewCellAccessoryNone detailColor:nil];
        }
        case SettingsSectionCast: {
            if (indexPath.row == 0) {
                NSString *deviceName = dlna.currentDevice ? [dlna.currentDevice displayName] : @"未选择";
                return [self cellWithTitle:@"投屏设备" detail:deviceName accessory:UITableViewCellAccessoryDisclosureIndicator detailColor:nil];
            }
            NSString *serverText = dlna.httpServer.isRunning ? [dlna.httpServer baseURLString] : @"开始投屏时自动启动";
            return [self cellWithTitle:@"内置 HTTP 服务" detail:serverText accessory:UITableViewCellAccessoryNone detailColor:nil];
        }
        case SettingsSectionMicrophone: {
            UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            cell.textLabel.numberOfLines = 0;
            cell.textLabel.font = [UIFont systemFontOfSize:14.0];
            cell.textLabel.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
            cell.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
            cell.textLabel.text = @"蓝牙话筒请直接连接蓝牙音箱 / 功放使用。iPad 只负责点歌台与歌词屏，不采集、不处理话筒音频（A7 芯片性能与 1GB 内存限制）。";
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            return cell;
        }
        case SettingsSectionLibrary: {
            if (indexPath.row == 0) {
                return [self cellWithTitle:(self.scanning ? @"正在扫描…" : @"重新扫描曲库") detail:@"" accessory:UITableViewCellAccessoryNone detailColor:nil];
            }
            return [self cellWithTitle:@"文件导入说明" detail:@"" accessory:UITableViewCellAccessoryDisclosureIndicator detailColor:nil];
        }
        case SettingsSectionAbout: {
            return [self cellWithTitle:@"K歌投屏 1.3.1" detail:@"iPad mini 2 · iOS 12 横屏 KTV 版" accessory:UITableViewCellAccessoryNone detailColor:nil];
        }
    }
    return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        UITableViewHeaderFooterView *hv = (UITableViewHeaderFooterView *)view;
        hv.textLabel.textColor = [UIColor colorWithRed:0.53 green:0.57 blue:0.69 alpha:1.0];
    }
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        UITableViewHeaderFooterView *hv = (UITableViewHeaderFooterView *)view;
        hv.textLabel.textColor = [UIColor colorWithRed:0.48 green:0.52 blue:0.65 alpha:1.0];
    }
}

#pragma mark - Table delegate

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    UITableViewCell *cell = [tableView cellForRowAtIndexPath:indexPath];
    switch (indexPath.section) {
        case SettingsSectionCache:
            if (indexPath.row == 0) {
                [self showCacheLimitOptionsFromCell:cell];
            } else if (indexPath.row == 3) {
                [self runCleanup];
            }
            break;
        case SettingsSectionAPISources:
            if (indexPath.row == 0) {
                [self.navigationController pushViewController:[[APISourceListViewController alloc] init] animated:YES];
            } else {
                [self confirmResetAPISources];
            }
            break;
        case SettingsSectionCast:
            if (indexPath.row == 0) {
                [self.navigationController pushViewController:[[CastDeviceViewController alloc] init] animated:YES];
            }
            break;
        case SettingsSectionLibrary:
            if (indexPath.row == 0) {
                [self rescanLibrary];
            } else {
                [self showImportHelp];
            }
            break;
        default:
            break;
    }
}

#pragma mark - Actions

- (void)showCacheLimitOptionsFromCell:(UITableViewCell *)cell {
    CacheManager *cache = [CacheManager sharedManager];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"缓存上限" message:@"在线下载的视频/音频缓存总容量上限" preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSNumber *option in [CacheManager limitOptions]) {
        long long bytes = [option longLongValue];
        NSString *title = [CacheManager displayNameForLimit:bytes];
        if (bytes == cache.cacheLimitBytes) {
            title = [title stringByAppendingString:@" ✓"];
        }
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            cache.cacheLimitBytes = bytes;
            [self.tableView reloadData];
            dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                NSUInteger evicted = [cache enforceLimit];
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self.tableView reloadData];
                    if (evicted > 0) {
                        [self showAlertWithTitle:@"已按新上限清理" message:[NSString stringWithFormat:@"已删除 %ld 首最久未播放的在线歌曲。", (long)evicted]];
                    }
                });
            });
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    // iPad 上 actionSheet 需要锚点
    sheet.popoverPresentationController.sourceView = cell;
    sheet.popoverPresentationController.sourceRect = cell.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)runCleanup {
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSUInteger evicted = [[CacheManager sharedManager] enforceLimit];
        dispatch_async(dispatch_get_main_queue(), ^{
            [weakSelf.tableView reloadData];
            if (evicted > 0) {
                [weakSelf showAlertWithTitle:@"清理完成" message:[NSString stringWithFormat:@"已按「最久未播放优先」删除 %ld 首在线歌曲。", (long)evicted]];
            } else {
                [weakSelf showAlertWithTitle:@"无需清理" message:@"当前缓存占用未超过上限。"];
            }
        });
    });
}

- (void)confirmResetAPISources {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"恢复默认 API 源" message:@"将恢复内置的 3 个源（酷狗MV / 酷我音乐 / 网易云音乐），你自定义的修改会丢失。" preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"恢复默认" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        [[APISourceManager sharedManager] resetToDefaults];
        [self.tableView reloadData];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)rescanLibrary {
    if (self.scanning) {
        return;
    }
    self.scanning = YES;
    [self.tableView reloadData];
    __weak typeof(self) weakSelf = self;
    [[LibraryScanner sharedScanner] scanAsyncWithCompletion:^(NSInteger imported, NSInteger updated) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        strongSelf.scanning = NO;
        [strongSelf.tableView reloadData];
        NSString *message = (imported == 0 && updated == 0)
            ? @"扫描完成，没有发现新文件。"
            : [NSString stringWithFormat:@"扫描完成：新增 %ld 首，更新 %ld 首。", (long)imported, (long)updated];
        [strongSelf showAlertWithTitle:@"扫描完成" message:message];
    }];
}

- (void)showImportHelp {
    NSString *message =
        @"方式一：用数据线连接电脑，iTunes（macOS 10.15 以下 / Windows）→ 设备 → 文件共享，或 Finder（macOS 10.15+）→ 选择「K歌投屏」，把文件拖入 Documents 目录；也可用爱思助手等工具导入。\n\n"
        @"方式二：App 内「在线」搜索下载，自动放入对应目录。\n\n"
        @"目录约定（Documents/）：\n"
        @"· vocal/  原唱视频或音频\n"
        @"· inst/   伴奏视频或音频\n"
        @"· lrc/    歌词，文件名与歌曲同名，如 周杰伦 - 晴天.lrc\n"
        @"· covers/ 封面，文件名与歌曲同名，如 周杰伦 - 晴天.jpg\n\n"
        @"配对规则：同名文件自动配对。例如 inst/晴天.mp4 + vocal/晴天.mp4，或 晴天_vocal.mp4 + 周杰伦 - 晴天_inst.mp4；也支持「歌手 - 歌名」命名。放入后回到「曲库」点「扫描」。";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"文件导入说明" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"知道了" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
