//
//  APISourceEditViewController.m
//  KaraokeCast
//

#import "APISourceEditViewController.h"
#import "APISourceManager.h"

@interface APISourceEditViewController () <UITextViewDelegate>
@property (nonatomic, assign) BOOL isNew;
@property (nonatomic, strong) APISource *draft;
@property (nonatomic, strong) UITextField *nameField;
@property (nonatomic, strong) UILabel *typeValueLabel;
@property (nonatomic, strong) UISwitch *enabledSwitch;
@property (nonatomic, strong) UITextView *searchView;
@property (nonatomic, strong) UITextView *downloadView;
@property (nonatomic, strong) UITextView *lyricView;
@end

@implementation APISourceEditViewController

- (instancetype)initWithSource:(APISource *)source {
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) {
        _isNew = (source == nil);
        // 新增时先以"酷我音乐"的默认模板作为草稿，用户可切换类型自动套用对应默认模板
        _draft = source ? [source copy] : [APISource defaultSourceWithType:APISourceTypeKuwo];
        if (source == nil) {
            _draft.sourceId = [[NSUUID UUID] UUIDString];
            _draft.name = @"";
        }
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.isNew ? @"添加 API 源" : @"编辑 API 源";
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"保存" style:UIBarButtonItemStyleDone target:self action:@selector(saveTapped)];
    self.tableView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;

    // 名称
    self.nameField = [[UITextField alloc] init];
    self.nameField.placeholder = @"如：酷我音乐";
    self.nameField.font = [UIFont systemFontOfSize:16.0];
    self.nameField.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.nameField.autocorrectionType = UITextAutocorrectionTypeNo;
    self.nameField.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.nameField.returnKeyType = UIReturnKeyDone;
    self.nameField.text = self.draft.name;

    self.typeValueLabel = [[UILabel alloc] init];
    self.typeValueLabel.font = [UIFont systemFontOfSize:15.0];
    self.typeValueLabel.textColor = [UIColor grayColor];
    self.typeValueLabel.textAlignment = NSTextAlignmentRight;
    self.typeValueLabel.text = [self.draft typeDisplayName];

    self.enabledSwitch = [[UISwitch alloc] init];
    self.enabledSwitch.on = self.draft.enabled;
    [self.enabledSwitch addTarget:self action:@selector(enabledChanged) forControlEvents:UIControlEventValueChanged];

    self.searchView = [self makeTemplateTextViewWithText:self.draft.searchURL];
    self.downloadView = [self makeTemplateTextViewWithText:self.draft.downloadURL];
    self.lyricView = [self makeTemplateTextViewWithText:self.draft.lyricURL];
}

- (UITextView *)makeTemplateTextViewWithText:(NSString *)text {
    UITextView *tv = [[UITextView alloc] init];
    tv.font = [UIFont systemFontOfSize:14.0];
    tv.autocorrectionType = UITextAutocorrectionTypeNo;
    tv.autocapitalizationType = UITextAutocapitalizationTypeNone;
    tv.keyboardType = UIKeyboardTypeURL;
    tv.scrollEnabled = YES;
    tv.backgroundColor = [UIColor clearColor];
    tv.text = text ?: @"";
    tv.delegate = self;
    return tv;
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 3; // 名称 / 类型 / 启用
    if (section == 1) return 3; // 搜索 / 下载 / 歌词 模板
    return 0;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) return @"基本信息";
    if (section == 1) return @"接口模板";
    return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) {
        return [NSString stringWithFormat:@"%@\n\n· 酷狗MV：搜索返回 data.lists[]（MvName / MvHash / Duration / Pic），下载模板用 {hash} 解析 mvdata.hd / sd 的 downurl，视频为 mp4 / mkv。\n· 酷我音乐：搜索返回单引号伪 JSON（abslist[]），下载模板用 {id}（模板中写 MUSIC_{id}）解析出音频 URL，歌词模板返回 lrclist。\n· 网易云音乐：搜索返回 result.songs[]，下载模板用 {id} 生成 302 外链（VIP/版权受限会失败），歌词模板返回 lrc.lyric。\n\n公共接口可能随时失效或调整，失效时请修改模板或停用该源。", [APISource templateHelpText]];
    }
    return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 1) {
        return indexPath.row == 2 ? 84.0 : 96.0;
    }
    return 48.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"名称";
            cell.textLabel.font = [UIFont systemFontOfSize:16.0];
            self.nameField.frame = CGRectMake(90.0, 0.0, cell.contentView.bounds.size.width - 106.0, 48.0);
            self.nameField.autoresizingMask = UIViewAutoresizingFlexibleWidth;
            [cell.contentView addSubview:self.nameField];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"解析类型";
            cell.textLabel.font = [UIFont systemFontOfSize:16.0];
            cell.selectionStyle = UITableViewCellSelectionStyleDefault;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            self.typeValueLabel.frame = CGRectMake(cell.contentView.bounds.size.width - 260.0, 0.0, 230.0, 48.0);
            self.typeValueLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
            [cell.contentView addSubview:self.typeValueLabel];
        } else {
            cell.textLabel.text = @"启用";
            cell.textLabel.font = [UIFont systemFontOfSize:16.0];
            self.enabledSwitch.center = CGPointMake(cell.contentView.bounds.size.width - 50.0, 24.0);
            self.enabledSwitch.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
            [cell.contentView addSubview:self.enabledSwitch];
        }
    } else if (indexPath.section == 1) {
        UITextView *tv = (indexPath.row == 0) ? self.searchView : (indexPath.row == 1 ? self.downloadView : self.lyricView);
        CGRect frame = cell.contentView.bounds;
        tv.frame = CGRectMake(10.0, 6.0, frame.size.width - 20.0, frame.size.height - 12.0);
        tv.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [cell.contentView addSubview:tv];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0 && indexPath.row == 1) {
        [self chooseType];
    }
}

#pragma mark - Actions

- (void)enabledChanged {
    // 保存时统一读取
}

- (void)chooseType {
    [self.view endEditing:YES];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"解析类型" message:@"不同类型对应不同的响应解析器，切换后会套用该类型的默认接口模板" preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSString *type in [APISource supportedTypes]) {
        NSString *title = [APISource displayNameForType:type];
        if ([type isEqualToString:self.draft.type]) {
            title = [title stringByAppendingString:@" ✓"];
        }
        __weak typeof(self) weakSelf = self;
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            [weakSelf switchToType:type];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
    sheet.popoverPresentationController.sourceView = cell ?: self.view;
    sheet.popoverPresentationController.sourceRect = cell ? cell.bounds : CGRectMake(self.view.bounds.size.width / 2.0, self.view.bounds.size.height / 2.0, 1.0, 1.0);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)switchToType:(NSString *)newType {
    if ([newType isEqualToString:self.draft.type]) {
        return;
    }
    APISource *oldDefault = [APISource defaultSourceWithType:self.draft.type];
    // 当前内容仍是旧类型默认值（或为空）时，自动套用新类型默认模板；用户自定义过的内容保留
    BOOL searchIsDefault = [self.searchView.text isEqualToString:oldDefault.searchURL] || self.searchView.text.length == 0;
    BOOL downloadIsDefault = [self.downloadView.text isEqualToString:oldDefault.downloadURL] || self.downloadView.text.length == 0;
    BOOL lyricIsDefault = [self.lyricView.text isEqualToString:oldDefault.lyricURL] || self.lyricView.text.length == 0;

    self.draft.type = newType;
    self.draft.video = [APISource isVideoType:newType];
    APISource *newDefault = [APISource defaultSourceWithType:newType];
    if (searchIsDefault) self.searchView.text = newDefault.searchURL;
    if (downloadIsDefault) self.downloadView.text = newDefault.downloadURL;
    if (lyricIsDefault) self.lyricView.text = newDefault.lyricURL;
    self.typeValueLabel.text = [APISource displayNameForType:newType];
    [self.tableView reloadData];
    [self.tableView layoutIfNeeded];
}

- (void)saveTapped {
    [self.view endEditing:YES];
    NSString *name = [self.nameField.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *search = [self.searchView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *download = [self.downloadView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *lyric = [self.lyricView.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    NSString *problem = nil;
    if (name.length == 0) {
        problem = @"请填写名称";
    } else if (![[APISource supportedTypes] containsObject:self.draft.type]) {
        problem = @"请选择解析类型";
    } else if (![search hasPrefix:@"http://"] && ![search hasPrefix:@"https://"]) {
        problem = @"搜索 URL 模板需以 http:// 或 https:// 开头";
    } else if (![download hasPrefix:@"http://"] && ![download hasPrefix:@"https://"]) {
        problem = @"下载 URL 模板需以 http:// 或 https:// 开头";
    } else if (lyric.length > 0 && ![lyric hasPrefix:@"http://"] && ![lyric hasPrefix:@"https://"]) {
        problem = @"歌词 URL 模板需以 http:// 或 https:// 开头（或留空）";
    }
    if (problem) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"无法保存" message:problem preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }

    self.draft.name = name;
    self.draft.searchURL = search;
    self.draft.downloadURL = download;
    self.draft.lyricURL = lyric;
    self.draft.enabled = self.enabledSwitch.on;
    self.draft.video = [APISource isVideoType:self.draft.type];

    APISourceManager *manager = [APISourceManager sharedManager];
    if (self.isNew) {
        [manager addSource:self.draft];
    } else {
        NSMutableArray<APISource *> *list = [[manager sources] mutableCopy];
        BOOL replaced = NO;
        for (NSUInteger i = 0; i < list.count; i++) {
            if ([list[i].sourceId isEqualToString:self.draft.sourceId]) {
                list[i] = [self.draft copy];
                replaced = YES;
                break;
            }
        }
        if (!replaced) {
            [list addObject:[self.draft copy]];
        }
        [manager saveSources:list];
    }
    if (self.onSave) {
        self.onSave(self.draft);
    }
    [self.navigationController popViewControllerAnimated:YES];
}

@end
