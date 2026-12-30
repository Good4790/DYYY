#import "DYYYCompat.h"
#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// 兼容性自检报告页：列出当前抖音版本下缺失的 hook 目标类
@interface DYYYCompatReportViewController : UIViewController

/// 从任意控制器以导航栏形式弹出
+ (void)presentFromViewController:(UIViewController *)viewController;

@end

NS_ASSUME_NONNULL_END
