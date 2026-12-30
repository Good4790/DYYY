#import "DYYYViewHider.h"
#import "DYYYCompat.h"
#import <objc/runtime.h>

static NSMutableArray<NSMutableDictionary<NSString *, NSString *> *> *gDYYYHiderReport = nil;
static NSMutableSet<NSString *> *gDYYYHiderHookedClasses = nil;

@implementation DYYYViewHider

+ (void)load {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      gDYYYHiderReport = [NSMutableArray array];
      gDYYYHiderHookedClasses = [NSMutableSet set];
    });
}

+ (NSMutableArray<NSMutableDictionary<NSString *, NSString *> *> *)reportStore {
    [self load];
    return gDYYYHiderReport;
}

+ (BOOL)isUIViewSubclass:(Class)cls {
    Class cursor = cls;
    Class uiView = [UIView class];
    NSInteger guard = 0;
    while (cursor && guard++ < 64) {
        if (cursor == uiView) {
            return YES;
        }
        cursor = class_getSuperclass(cursor);
    }
    return NO;
}

/// 类「自己」是否实现了该选择子（不含继承）。继承来的不能挂，否则会污染父类。
+ (BOOL)class:(Class)cls ownsSelector:(SEL)sel {
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    BOOL owns = NO;
    for (unsigned int i = 0; i < count; i++) {
        if (method_getName(methods[i]) == sel) {
            owns = YES;
            break;
        }
    }
    if (methods) {
        free(methods);
    }
    return owns;
}

+ (BOOL)installWithTag:(NSString *)tag
            candidates:(NSArray<NSString *> *)candidates
                action:(void (^)(UIView *view))action {
    if (tag.length == 0 || candidates.count == 0 || !action) {
        return NO;
    }

    SEL sel = @selector(layoutSubviews);
    for (NSString *name in candidates) {
        if (name.length == 0) {
            continue;
        }
        Class cls = NSClassFromString(name);
        if (!cls) {
            cls = [DYYYCompat resolveClass:name];
        }
        if (!cls) {
            continue;
        }
        if (![self isUIViewSubclass:cls]) {
            continue;
        }
        if (![self class:cls ownsSelector:sel]) {
            continue;
        }

        NSString *key = NSStringFromClass(cls);
        if ([gDYYYHiderHookedClasses containsObject:key]) {
            [self recordTag:tag bound:key];
            return YES;
        }

        Method method = class_getInstanceMethod(cls, sel);
        if (!method) {
            continue;
        }
        IMP original = method_getImplementation(method);
        if (!original) {
            continue;
        }
        __block IMP origIMP = original;
        IMP replacement = imp_implementationWithBlock(^(__unsafe_unretained UIView *view) {
          if (origIMP) {
              ((void (*)(id, SEL))origIMP)(view, sel);
          }
          @try {
              action(view);
          } @catch (__unused NSException *exception) {
          }
        });
        method_setImplementation(method, replacement);
        [gDYYYHiderHookedClasses addObject:key];
        [self recordTag:tag bound:key];
        return YES;
    }

    [self recordTag:tag bound:@"-"];
    return NO;
}

+ (void)registerUnsupportedTag:(NSString *)tag candidates:(NSArray<NSString *> *)candidates {
    if (tag.length == 0) {
        return;
    }
    [self recordTag:tag bound:@"-"];
}

+ (void)recordTag:(NSString *)tag bound:(NSString *)bound {
    NSMutableArray<NSMutableDictionary<NSString *, NSString *> *> *store = [self reportStore];
    for (NSMutableDictionary<NSString *, NSString *> *item in store) {
        if ([item[@"tag"] isEqualToString:tag]) {
            item[@"class"] = bound;
            return;
        }
    }
    [store addObject:[@{@"tag" : tag, @"class" : bound} mutableCopy]];
}

+ (NSArray<NSDictionary<NSString *, NSString *> *> *)report {
    return [[self reportStore] copy];
}

@end
