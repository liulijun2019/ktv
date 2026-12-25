//
//  ArtistListViewController.m
//  KaraokeCast
//

#import "ArtistListViewController.h"
#import "DatabaseManager.h"

@interface ArtistListViewController ()
@property (nonatomic, strong) NSArray<NSDictionary *> *artists;
@end

@implementation ArtistListViewController

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.navigationController.isNavigationBarHidden) {
        [self.navigationController setNavigationBarHidden:NO animated:animated];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"按歌手筛选";
    self.view.backgroundColor = [UIColor colorWithRed:0.035 green:0.05 blue:0.10 alpha:1.0];
    self.tableView.backgroundColor = [UIColor colorWithRed:0.035 green:0.05 blue:0.10 alpha:1.0];
    self.tableView.separatorColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    self.artists = [[DatabaseManager sharedManager] artistsWithCounts];
    UIView *footer = [[UIView alloc] initWithFrame:CGRectZero];
    footer.backgroundColor = [UIColor clearColor];
    self.tableView.tableFooterView = footer;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.artists.count + 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"artistCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:@"artistCell"];
    }
    NSString *artist = nil;
    NSString *detail = nil;
    if (indexPath.row == 0) {
        artist = @"全部歌手";
        NSInteger total = 0;
        for (NSDictionary *item in self.artists) {
            total += [item[@"count"] integerValue];
        }
        detail = [NSString stringWithFormat:@"%ld 首", (long)total];
    } else {
        NSDictionary *item = self.artists[(NSUInteger)(indexPath.row - 1)];
        artist = item[@"artist"];
        detail = [NSString stringWithFormat:@"%ld 首", (long)[item[@"count"] integerValue]];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    cell.textLabel.text = artist;
    cell.detailTextLabel.text = detail;
    cell.detailTextLabel.textColor = [UIColor colorWithRed:0.58 green:0.62 blue:0.73 alpha:1.0];
    cell.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.05];
    BOOL isSelected = (indexPath.row == 0)
        ? (self.selectedArtist.length == 0)
        : [self.selectedArtist isEqualToString:artist];
    cell.accessoryType = isSelected ? UITableViewCellAccessoryCheckmark : (indexPath.row == 0 ? UITableViewCellAccessoryNone : UITableViewCellAccessoryNone);
    cell.textLabel.textColor = isSelected ? [UIColor colorWithRed:1.0 green:0.82 blue:0.36 alpha:1.0] : [UIColor colorWithWhite:0.92 alpha:1.0];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSString *artist = nil;
    if (indexPath.row > 0) {
        artist = self.artists[(NSUInteger)(indexPath.row - 1)][@"artist"];
    }
    if (self.onSelect) {
        self.onSelect(artist);
    }
    [self.navigationController popViewControllerAnimated:YES];
}

@end
