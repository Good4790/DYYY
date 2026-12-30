#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 扫描完成通知（主线程发出）
extern NSString *const DYYYCompatScanFinishedNotification;

/**
 * 兼容自检（加固层）
 *
 * 解决的问题：DYYY 依赖 300+ 个抖音私有类，抖音升级后类改名/移除时 Logos 的 %hook
 * 会静默失效，用户只看到「功能没了」，开发者还得人肉翻代码找。
 * 这里在启动时后台扫一遍全部依赖类，产出「已找到 / 缺失」清单，并在设置页可见。
 */
@interface DYYYCompat : NSObject

/// 启动时调用一次；后台队列执行，不阻塞抖音启动
+ (void)runScanIfNeeded;

/// 强制重新扫描（设置页「重新检测」）
+ (void)rescanWithCompletion:(void (^ _Nullable)(void))completion;

/// 扫描是否已有结果
+ (BOOL)hasScanned;

/// hook 目标类：总数 / 命中数 / 缺失类名
+ (NSInteger)hookClassTotal;
+ (NSInteger)hookClassFound;
+ (NSArray<NSString *> *)missingHookClasses;

/// 仅运行时引用的类（NSClassFromString / objc_getClass / %c）：总数 / 缺失类名
+ (NSInteger)runtimeClassTotal;
+ (NSArray<NSString *> *)missingRuntimeClasses;

/// 一行摘要，例如「hook 目标 275 个：找到 271 / 缺失 4」
+ (NSString *)summaryLine;

/// 完整文本报告（可复制）
+ (NSString *)reportText;

/// 某个 hook 类被 hook 的方法数，用于衡量失效影响面；未知返回 0
+ (NSInteger)hookCountForClass:(NSString *)className;

/// 别名兜底命中的记录：请求名 -> 实际使用的类名（只在两者不同时记录）
+ (NSDictionary<NSString *, NSString *> *)aliasMappings;

/// 类解析兜底：精确命中 → 去模块前缀命中 → 后缀索引命中；找不到返回 Nil
+ (Class)resolveClass:(NSString *)className;

@end

/// 动态取类的统一入口：替代裸 objc_getClass，多一层别名兜底（NSString 版）
#define DYYYClass(name) [DYYYCompat resolveClass:(name)]

/// 同上，C 字符串版（源码里大量 objc_getClass("Xxx") 用这个替换）
static inline Class DYYYClassC(const char *name) {
    return name ? [DYYYCompat resolveClass:@(name)] : Nil;
}

NS_ASSUME_NONNULL_END
