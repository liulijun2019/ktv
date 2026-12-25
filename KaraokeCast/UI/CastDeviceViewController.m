//
//  CastDeviceViewController.m
//  KaraokeCast
//

#import "CastDeviceViewController.h"
#import "DLNAManager.h"

@interface CastDeviceViewController ()
@property (nonatomic, strong) NSArray<DLNADevice *> *devices;
@property (nonatomic, assign) BOOL scanning;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIBarButtonItem *rescanButton;
@end

@implementation CastDeviceViewController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStylePlain];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"选择投屏设备";
    self.devices = @[];

    self.rescanButton = [[UIBarButtonItem alloc] initWithTitle:@"重新搜索" style:UIBarButtonItemStylePlain target:self action:@selector(startScan)];
    self.navigationItem.rightBarButtonItem = self.rescanButton;
    if (self.showsCancelButton) {
        self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消" style:UIBarButtonItemStylePlain target:self action:@selector(cancelTapped)];
    }

    self.tableView.rowHeight = 66.0;
    self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.tableView.bounds.size.width, 64)];
    self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 8, header.bounds.size.width - 32, 48)];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.font = [UIFont systemFontOfSize:13.0];
    self.statusLabel.textColor = [UIColor grayColor];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [header addSubview:self.statusLabel];
    self.tableView.tableHeaderView = header;

    [self startScan];
}

- (void)dealloc {
    // 页面销毁时忽略仍在途的扫描回调
    self.statusLabel = nil;
}

- (void)updateStatus {
    if (!self.statusLabel) {
        return;
    }
    if (self.scanning) {
        self.rescanButton.enabled = NO;
        self.statusLabel.text = @"正在搜索局域网内的电视 / 音箱…（约 4 秒）\n请确保电视已开机且与 iPad 连接同一 Wi-Fi";
    } else {
        self.rescanButton.enabled = YES;
        if (self.devices.count == 0) {
            self.statusLabel.text = @"未发现 DLNA 投屏设备\n请确认电视支持 DLNA / 多屏互动并已开机，或在电视上打开投屏应用后点「重新搜索」";
        } else {
            self.statusLabel.text = [NSString stringWithFormat:@"找到 %lu 台设备，点击即可投屏", (unsigned long)self.devices.count];
        }
    }
}

- (void)startScan {
    if (self.scanning) {
        return;
    }
    self.scanning = YES;
    self.devices = @[];
    [self.tableView reloadData];
    [self updateStatus];

    __weak typeof(self) weakSelf = self;
    [[DLNAManager sharedManager] discoverDevicesWithCompletion:^(NSArray<DLNADevice *> *devices) {
        typeof(self) strongSelf = weakSelf;
        if (!strongSelf || !strongSelf.statusLabel) {
            return;
        }
        strongSelf.scanning = NO;
        strongSelf.devices = devices ?: @[];
        [strongSelf.tableView reloadData];
        [strongSelf updateStatus];
    }];
}

- (void)cancelTapped {
    if (self.onCancel) {
        self.onCancel();
    } else {
        [self.navigationController dismissViewControllerAnimated:YES completion:nil];
    }
}

#pragma mark - Table view

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.devices.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"deviceCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"deviceCell"];
    }
    DLNADevice *device = self.devices[(NSUInteger)indexPath.row];
    cell.textLabel.text = [device displayName];
    NSMutableArray *parts = [NSMutableArray array];
    if (device.manufacturer.length > 0) [parts addObject:device.manufacturer];
    if (device.modelName.length > 0) [parts addObject:device.modelName];
    if (device.host.length > 0) [parts addObject:device.host];
    cell.detailTextLabel.text = [parts componentsJoinedByString:@" · "];
    cell.detailTextLabel.textColor = [UIColor grayColor];

    DLNADevice *current = [DLNAManager sharedManager].currentDevice;
    BOOL isCurrent = NO;
    if (current) {
        if (device.udn.length > 0 && current.udn.length > 0) {
            isCurrent = [device.udn isEqualToString:current.udn];
        } else {
            isCurrent = [device.avTransportControlURL isEqualToString:current.avTransportControlURL];
        }
    }
    cell.accessoryType = isCurrent ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row >= (NSInteger)self.devices.count) {
        return;
    }
    DLNADevice *device = self.devices[(NSUInteger)indexPath.row];
    [[DLNAManager sharedManager] selectDevice:device];
    if (self.onSelect) {
        self.onSelect(device);
    } else {
        [self.navigationController popViewControllerAnimated:YES];
    }
}

@end
