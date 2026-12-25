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

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"按歌手筛选";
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
    cell.detailTextLabel.textColor = [UIColor grayColor];
    BOOL isSelected = (indexPath.row == 0)
        ? (self.selectedArtist.length == 0)
        : [self.selectedArtist isEqualToString:artist];
    cell.accessoryType = isSelected ? UITableViewCellAccessoryCheckmark : (indexPath.row == 0 ? UITableViewCellAccessoryNone : UITableViewCellAccessoryNone);
    cell.textLabel.textColor = isSelected ? self.view.tintColor : [UIColor blackColor];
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
