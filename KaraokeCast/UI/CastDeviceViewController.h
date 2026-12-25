//
//  CastDeviceViewController.h
//  KaraokeCast
//
//  投屏设备选择：SSDP 扫描 → 列表展示 → 选择后持久化为当前投屏设备。
//

#import <UIKit/UIKit.h>
#import "DLNADevice.h"

@interface CastDeviceViewController : UITableViewController

/// 以模态方式弹出时显示左上角「取消」按钮
@property (nonatomic, assign) BOOL showsCancelButton;
/// 选中设备回调（点击后由调用方决定 dismiss/后续动作）
@property (nonatomic, copy) void (^onSelect)(DLNADevice *device);
/// 点击取消回调（模态弹出时由调用方 dismiss）
@property (nonatomic, copy) void (^onCancel)(void);

@end
