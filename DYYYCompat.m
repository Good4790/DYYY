#import "DYYYCompat.h"
#import "DYYYViewHider.h"
#import "DYYYCompatManifest.h"
#import <objc/runtime.h>
#import <mach-o/dyld.h>

static NSString *const kCompatSummaryKey = @"DYYYCompatSummary";
static NSString *const kCompatMissingHookKey = @"DYYYCompatMissingHookClasses";
static NSString *const kCompatMissingRuntimeKey = @"DYYYCompatMissingRuntimeClasses";
static NSString *const kCompatScanTimeKey = @"DYYYCompatScanTime";

NSString *const DYYYCompatScanFinishedNotification = @"DYYYCompatScanFinishedNotification";

static NSMutableDictionary<NSString *, NSString *> *sClassIndex = nil;
static NSMutableArray<NSString *> *sMissingHook = nil;
static NSMutableArray<NSString *> *sMissingRuntime = nil;
static NSInteger sFoundHook = -1;
static BOOL sScanned = NO;
static NSMutableDictionary<NSString *, NSString *> *sAliases = nil;
static dispatch_queue_t sScanQueue = nil;

@implementation DYYYCompat

#pragma mark - 类索引

/// 一次性建立「全名 / 去模块前缀的简单名」→ 真实类名 的索引。
/// 关键：绝对不能用 objc_getClassList —— 它会触发 realizeAllClasses()，
/// 把全进程未实化类（含 Swift/CoreAudioKit 这类带慢 +initialize 的类）一次性初始化，
/// 在 %ctor（dyld 初始化栈内）调用会直接把启动拖过 20s 看门狗（0x8BADF00D，实测 iPhone 14 Pro / iOS 16.1.2）。
/// objc_copyClassNamesForImage 只读类名字符串、不初始化类，循环结束再用 objc_getClass 按需取单个类。
static void DYYYBuildClassIndex(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      sClassIndex = [NSMutableDictionary dictionary];
      uint32_t imageCount = _dyld_image_count();
      for (uint32_t i = 0; i < imageCount; i++) {
          const char *imageName = _dyld_get_image_name(i);
          if (!imageName) {
              continue;
          }
          unsigned int count = 0;
          const char **names = objc_copyClassNamesForImage(imageName, &count);
          if (!names) {
              continue;
          }
          for (unsigned int k = 0; k < count; k++) {
              const char *rawName = names[k];
              if (!rawName) {
                  continue;
              }
              NSString *fullName = @(rawName);
              if (fullName.length == 0 || sClassIndex[fullName]) {
                  continue;
              }
              sClassIndex[fullName] = fullName;
              NSRange dot = [fullName rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"."]
                                                      options:NSBackwardsSearch];
              if (dot.location != NSNotFound) {
                  NSString *simpleName = [fullName substringFromIndex:dot.location + 1];
                  if (simpleName.length > 0 && !sClassIndex[simpleName]) {
                      sClassIndex[simpleName] = fullName;
                  }
              }
          }
          free(names);
      }
    });
}

/// 索引里存的是名字，取类时才实化这一个类
static Class DYYYClassFromIndex(NSString *key) {
    NSString *realName = sClassIndex[key];
    if (realName.length == 0) {
        return Nil;
    }
    return objc_getClass(realName.UTF8String);
}

/// 兜底命中必须同名（全名一致，或以 ".简单名" 结尾），避免不同模块里同名类被误挂
static BOOL DYYYNameMatches(NSString *requested, Class cls) {
    if (!cls) {
        return NO;
    }
    NSString *found = @(class_getName(cls));
    if ([found isEqualToString:requested]) {
        return YES;
    }
    NSRange dot = [requested rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"."]
                                             options:NSBackwardsSearch];
    NSString *simple = dot.location == NSNotFound ? requested : [requested substringFromIndex:dot.location + 1];
    return [found hasSuffix:[@"." stringByAppendingString:simple]] || [found isEqualToString:simple];
}

+ (Class)resolveClass:(NSString *)className {
    if (className.length == 0) {
        return Nil;
    }
    Class cls = objc_getClass(className.UTF8String);
    if (cls) {
        return cls;
    }
    DYYYBuildClassIndex();
    cls = DYYYClassFromIndex(className);
    if (DYYYNameMatches(className, cls)) {
        if (!sAliases) {
            sAliases = [NSMutableDictionary dictionary];
        }
        @synchronized(sAliases) {
            sAliases[className] = @(class_getName(cls));
        }
        return cls;
    }
    NSRange dot = [className rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"."]
                                             options:NSBackwardsSearch];
    if (dot.location != NSNotFound) {
        NSString *simpleName = [className substringFromIndex:dot.location + 1];
        const char *raw = simpleName.UTF8String;
        Class exact = raw ? objc_getClass(raw) : Nil;
        if (DYYYNameMatches(className, exact)) {
            if (!sAliases) {
                sAliases = [NSMutableDictionary dictionary];
            }
            @synchronized(sAliases) {
                sAliases[className] = @(class_getName(exact));
            }
            return exact;
        }
        Class fuzzy = DYYYClassFromIndex(simpleName);
        if (DYYYNameMatches(className, fuzzy)) {
            if (!sAliases) {
                sAliases = [NSMutableDictionary dictionary];
            }
            @synchronized(sAliases) {
                sAliases[className] = @(class_getName(fuzzy));
            }
            return fuzzy;
        }
    }
    return Nil;
}

+ (NSDictionary<NSString *, NSString *> *)aliasMappings {
    if (sAliases) {
        return [sAliases copy];
    }
    NSDictionary *stored = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"DYYYCompatAliases"];
    return stored ?: @{};
}

#pragma mark - 扫描

+ (NSInteger)hookCountForClass:(NSString *)className {
    if (className.length == 0) {
        return 0;
    }
    for (int i = 0; i < kDYYYHookClassCount; i++) {
        const char *name = kDYYYHookClassEntries[i].name;
        if (name && strcmp(name, className.UTF8String) == 0) {
            return kDYYYHookClassEntries[i].hookCount;
        }
    }
    return 0;
}

+ (void)performScan {
    if (!sAliases) {
        sAliases = [NSMutableDictionary dictionary];
    }
    [sAliases removeAllObjects];

    NSMutableArray<NSString *> *missingHook = [NSMutableArray array];
    NSInteger foundHook = 0;
    for (int i = 0; i < kDYYYHookClassCount; i++) {
        NSString *name = @(kDYYYHookClassEntries[i].name);
        if ([self resolveClass:name]) {
            foundHook++;
        } else {
            [missingHook addObject:name];
        }
    }

    NSMutableArray<NSString *> *missingRuntime = [NSMutableArray array];
    for (int i = 0; i < kDYYYRuntimeClassCount; i++) {
        NSString *name = @(kDYYYRuntimeClassNames[i]);
        if (![self resolveClass:name]) {
            [missingRuntime addObject:name];
        }
    }

    // 缺失多的排前面：影响面大的先看
    [missingHook sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
      NSInteger ca = [DYYYCompat hookCountForClass:a];
      NSInteger cb = [DYYYCompat hookCountForClass:b];
      if (ca == cb) {
          return [a compare:b];
      }
      return ca > cb ? NSOrderedAscending : NSOrderedDescending;
    }];

    sFoundHook = foundHook;
    sMissingHook = missingHook;
    sMissingRuntime = missingRuntime;
    sScanned = YES;

    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"MM-dd HH:mm";
    NSString *scanTime = [formatter stringFromDate:[NSDate date]];

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setObject:@(foundHook) forKey:@"DYYYCompatFoundHookCount"];
    [defaults setObject:missingHook forKey:kCompatMissingHookKey];
    [defaults setObject:missingRuntime forKey:kCompatMissingRuntimeKey];
    [defaults setObject:scanTime forKey:kCompatScanTimeKey];
    [defaults setObject:[self aliasMappings] forKey:@"DYYYCompatAliases"];
    [defaults setObject:[self summaryLineFromFound:foundHook missing:missingHook.count] forKey:kCompatSummaryKey];

    dispatch_async(dispatch_get_main_queue(), ^{
      [[NSNotificationCenter defaultCenter] postNotificationName:DYYYCompatScanFinishedNotification object:nil];
    });
}

+ (NSString *)summaryLineFromFound:(NSInteger)found missing:(NSUInteger)missing {
    return [NSString stringWithFormat:@"hook 目标 %d 个：找到 %ld / 缺失 %lu", kDYYYHookClassCount, (long)found, (unsigned long)missing];
}

+ (void)runScanIfNeeded {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      if (!sScanQueue) {
          sScanQueue = dispatch_queue_create("com.dyyy.compat.scan", DISPATCH_QUEUE_SERIAL);
      }
      // 延后到启动完成后再扫：%ctor 还跑在 dyld 初始化栈里，
      // 此时去 objc_getClass 一大批类会触发它们的 +initialize，和主线程的启动流程互相等，同样会吃看门狗。
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), sScanQueue, ^{
        if (!sScanned) {
            [DYYYCompat performScan];
        }
      });
    });
}

+ (void)rescanWithCompletion:(void (^)(void))completion {
    if (!sScanQueue) {
        sScanQueue = dispatch_queue_create("com.dyyy.compat.scan", DISPATCH_QUEUE_SERIAL);
    }
    // 重建索引，捕捉新版抖音里改名后的类
    dispatch_async(sScanQueue, ^{
      sScanned = NO;
      [DYYYCompat performScan];
      if (completion) {
          dispatch_async(dispatch_get_main_queue(), completion);
      }
    });
}

#pragma mark - 结果读取

+ (BOOL)hasScanned {
    if (sScanned) {
        return YES;
    }
    return [[NSUserDefaults standardUserDefaults] objectForKey:kCompatSummaryKey] != nil;
}

+ (NSInteger)hookClassTotal {
    return kDYYYHookClassCount;
}

+ (NSInteger)hookClassFound {
    if (sFoundHook >= 0) {
        return sFoundHook;
    }
    NSNumber *stored = [[NSUserDefaults standardUserDefaults] objectForKey:@"DYYYCompatFoundHookCount"];
    return stored ? stored.integerValue : -1;
}

+ (NSArray<NSString *> *)missingHookClasses {
    if (sMissingHook) {
        return sMissingHook;
    }
    NSArray *stored = [[NSUserDefaults standardUserDefaults] arrayForKey:kCompatMissingHookKey];
    return stored ?: @[];
}

+ (NSInteger)runtimeClassTotal {
    return kDYYYRuntimeClassCount;
}

+ (NSArray<NSString *> *)missingRuntimeClasses {
    if (sMissingRuntime) {
        return sMissingRuntime;
    }
    NSArray *stored = [[NSUserDefaults standardUserDefaults] arrayForKey:kCompatMissingRuntimeKey];
    return stored ?: @[];
}

+ (NSString *)summaryLine {
    NSInteger found = [self hookClassFound];
    NSUInteger missing = [self missingHookClasses].count;
    if (found < 0) {
        return @"尚未检测";
    }
    return [self summaryLineFromFound:found missing:missing];
}

+ (NSString *)reportText {
    NSMutableString *text = [NSMutableString string];
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *scanTime = [defaults stringForKey:kCompatScanTimeKey] ?: @"-";
    [text appendFormat:@"DYYY 兼容性自检报告\n检测时间：%@\n%@\n", scanTime, [self summaryLine]];

    NSArray<NSString *> *missingHook = [self missingHookClasses];
    [text appendFormat:@"\n一、缺失的 hook 目标（%lu 个，对应功能已失效）\n", (unsigned long)missingHook.count];
    if (missingHook.count == 0) {
        [text appendString:@"（无，全部命中）\n"];
    } else {
        for (NSString *name in missingHook) {
            [text appendFormat:@"- %@  (%ld 处 hook)\n", name, (long)[self hookCountForClass:name]];
        }
    }

    NSArray<NSString *> *missingRuntime = [self missingRuntimeClasses];
    [text appendFormat:@"\n二、缺失的运行时引用类（%lu 个，可能只是该分支未走到）\n", (unsigned long)missingRuntime.count];
    if (missingRuntime.count == 0) {
        [text appendString:@"（无）\n"];
    } else {
        for (NSString *name in missingRuntime) {
            [text appendFormat:@"- %@\n", name];
        }
    }
    NSDictionary<NSString *, NSString *> *aliases = [self aliasMappings];
    [text appendFormat:@"\n三、别名兜底命中（%lu 个，类名变了但已自动改指）\n", (unsigned long)aliases.count];
    if (aliases.count == 0) {
        [text appendString:@"（无）\n"];
    } else {
        for (NSString *key in [aliases.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
            [text appendFormat:@"- %@ -> %@\n", key, aliases[key]];
        }
    }

    NSArray<NSDictionary<NSString *, NSString *> *> *hiders = [DYYYViewHider report];
    [text appendFormat:@"\n四、版本自适应绑定（%lu 项）\n", (unsigned long)hiders.count];
    if (hiders.count == 0) {
        [text appendString:@"（无）\n"];
    } else {
        for (NSDictionary<NSString *, NSString *> *item in hiders) {
            NSString *bound = item[@"class"];
            if ([bound isEqualToString:@"-"]) {
                [text appendFormat:@"- %@：当前版本无可挂载替代（功能暂不可用）\n", item[@"tag"]];
            } else {
                [text appendFormat:@"- %@ -> %@\n", item[@"tag"], bound];
            }
        }
    }
    return text;
}

@end
