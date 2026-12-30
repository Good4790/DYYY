#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/**
 * 版本自适应的「装饰视图」挂载器
 *
 * 抖音升级把某个装饰视图类改名/删掉后，Logos 的 %hook 变成死代码。
 * 这里不猜类名硬改 %hook，而是在运行时按候选表逐个试：
 *   1) 类必须存在；
 *   2) 必须是 UIView 的子类（排除 Component / Model / DTO 这类同名候选）；
 *   3) 必须「自己」实现 layoutSubviews（否则 MSHook 会挂到父类上，
 *      等于全 App 的 UIView 都被改，性能与稳定性都会崩）。
 * 三条都满足才挂，并把「某个功能最终绑到了哪个类」写进自检报告，
 * 用户/开发者一眼能看出这个版本还有哪些功能真的生效。
 */
@interface DYYYViewHider : NSObject

/// 尝试把 action 挂到 candidates 里第一个安全可挂的类的 layoutSubviews 之后
+ (BOOL)installWithTag:(NSString *)tag
            candidates:(NSArray<NSString *> *)candidates
                action:(void (^)(UIView *view))action;

/// 绑定结果：@{@"tag": 功能名, @"class": 实际绑定的类名或 @"-"}
+ (NSArray<NSDictionary<NSString *, NSString *> *> *)report;

/// 只登记「无可挂载替代」的功能，用于在报告里标注为不支持
+ (void)registerUnsupportedTag:(NSString *)tag candidates:(NSArray<NSString *> *)candidates;

@end

NS_ASSUME_NONNULL_END
