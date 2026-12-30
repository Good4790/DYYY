#import "DYYYCompatReportViewController.h"
#import "DYYYCompat.h"
#import "DYYYViewHider.h"

@interface DYYYCompatReportViewController () <UITableViewDataSource, UITableViewDelegate>
@property(nonatomic, strong) UITableView *tableView;
@property(nonatomic, strong) UILabel *summaryLabel;
@property(nonatomic, copy) NSArray<NSString *> *missingHook;
@property(nonatomic, copy) NSArray<NSString *> *missingRuntime;
@property(nonatomic, copy) NSDictionary<NSString *, NSString *> *aliases;
@property(nonatomic, copy) NSArray<NSDictionary<NSString *, NSString *> *> *hiders;
@end

@implementation DYYYCompatReportViewController

+ (void)presentFromViewController:(UIViewController *)viewController {
    if (!viewController) {
        return;
    }
    DYYYCompatReportViewController *report = [[DYYYCompatReportViewController alloc] init];
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:report];
    nav.modalPresentationStyle = UIModalPresentationFullScreen;
    [viewController presentViewController:nav animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"兼容性自检";
    self.view.backgroundColor = [UIColor systemGroupedBackgroundColor];

    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"关闭"
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(closeTapped)];
    self.navigationItem.rightBarButtonItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"复制"
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(copyTapped)],
        [[UIBarButtonItem alloc] initWithTitle:@"重新检测"
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(rescanTapped)]
    ];

    self.summaryLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 0, self.view.bounds.size.width - 32, 0)];
    self.summaryLabel.numberOfLines = 0;
    self.summaryLabel.font = [UIFont systemFontOfSize:13];
    self.summaryLabel.textColor = [UIColor secondaryLabelColor];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 44;
    [self.view addSubview:self.tableView];

    [NSLayoutConstraint activateConstraints:@[
        [self.tableView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.tableView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.tableView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.tableView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(scanFinished:)
                                                 name:DYYYCompatScanFinishedNotification
                                               object:nil];
    [self reloadResults];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)scanFinished:(NSNotification *)note {
    [self reloadResults];
}

- (void)reloadResults {
    self.missingHook = [DYYYCompat missingHookClasses];
    self.missingRuntime = [DYYYCompat missingRuntimeClasses];
    self.aliases = [DYYYCompat aliasMappings];
    self.hiders = [DYYYViewHider report];
    [self.tableView reloadData];
    [self updateSummary];
}

- (void)updateSummary {
    NSInteger total = [DYYYCompat hookClassTotal];
    NSInteger found = [DYYYCompat hookClassFound];
    NSUInteger missing = self.missingHook.count;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *scanTime = [defaults stringForKey:@"DYYYCompatScanTime"] ?: @"-";

    if (found < 0) {
        self.summaryLabel.text = @"正在检测…";
    } else {
        self.summaryLabel.text = [NSString stringWithFormat:
                                               @"检测时间 %@\n当前抖音版本：hook 目标 %ld 个，命中 %ld，缺失 %lu。\n"
                                               @"缺失项对应的功能会静默失效；缺失 3 处以上的类建议优先适配。",
                                               scanTime, (long)total, (long)found, (unsigned long)missing];
    }
}

#pragma mark - 操作

- (void)closeTapped {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)copyTapped {
    NSString *text = [DYYYCompat reportText];
    [UIPasteboard generalPasteboard].string = text ?: @"";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"已复制"
                                                                   message:@"完整报告已写入剪贴板"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)rescanTapped {
    self.summaryLabel.text = @"正在重新检测…";
    __weak typeof(self) weakSelf = self;
    [DYYYCompat rescanWithCompletion:^{
      __strong typeof(weakSelf) self = weakSelf;
      [self reloadResults];
    }];
}

#pragma mark - UITableView

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return 4;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (section == 0) {
        return [NSString stringWithFormat:@"缺失的 hook 目标（%lu）", (unsigned long)self.missingHook.count];
    }
    if (section == 1) {
        return [NSString stringWithFormat:@"缺失的运行时引用类（%lu）", (unsigned long)self.missingRuntime.count];
    }
    if (section == 2) {
        return [NSString stringWithFormat:@"别名兜底命中（%lu）", (unsigned long)self.aliases.count];
    }
    return [NSString stringWithFormat:@"版本自适应绑定（%lu）", (unsigned long)self.hiders.count];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) {
        return @"括号内为该类在当前源码里被 hook 的方法数量，数量越多说明这一项失效的影响面越大。";
    }
    if (section == 1) {
        return @"这类只在 NSClassFromString / objc_getClass / %c() 里出现，缺失通常意味着某条分支在当前版本走不到。";
    }
    if (section == 2) {
        return @"这些类名在当前抖音版本里已经取不到原名，加固层按\"同名类\"自动改指到了实际类上；如仍失效，说明不只改了模块前缀。";
    }
    return @"老类被删除后，按候选表在运行时改挂到同功能的新类上；只有「是 UIView 子类且自己实现 layoutSubviews」的候选才会挂，避免污染父类。标为「-」的表示当前版本还没有可用替代。";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) {
        return self.missingHook.count == 0 ? 1 : self.missingHook.count;
    }
    if (section == 1) {
        return self.missingRuntime.count == 0 ? 1 : self.missingRuntime.count;
    }
    if (section == 2) {
        return self.aliases.count == 0 ? 1 : self.aliases.count;
    }
    return self.hiders.count == 0 ? 1 : self.hiders.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cellID = @"DYYYCompatCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
        cell.textLabel.adjustsFontSizeToFitWidth = YES;
        cell.textLabel.minimumScaleFactor = 0.7;
        cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    }

    if (indexPath.section == 3) {
        if (self.hiders.count == 0) {
            cell.textLabel.text = @"（无）";
            cell.detailTextLabel.text = @"没有登记自适应项";
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            return cell;
        }
        NSDictionary<NSString *, NSString *> *item = self.hiders[indexPath.row];
        NSString *bound = item[@"class"];
        cell.textLabel.text = item[@"tag"];
        if ([bound isEqualToString:@"-"]) {
            cell.textLabel.textColor = [UIColor secondaryLabelColor];
            cell.detailTextLabel.text = @"当前版本无可挂载替代";
        } else {
            cell.textLabel.textColor = [UIColor labelColor];
            cell.detailTextLabel.text = [NSString stringWithFormat:@"→ %@", bound];
        }
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return cell;
    }

    if (indexPath.section == 2) {
        if (self.aliases.count == 0) {
            cell.textLabel.text = @"（无）";
            cell.detailTextLabel.text = @"没有需要改指的类";
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            return cell;
        }
        NSString *requested = [self.aliases.allKeys sortedArrayUsingSelector:@selector(compare:)][indexPath.row];
        cell.textLabel.text = requested;
        cell.detailTextLabel.text = [NSString stringWithFormat:@"→ %@", self.aliases[requested]];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        return cell;
    }

    NSArray<NSString *> *list = indexPath.section == 0 ? self.missingHook : self.missingRuntime;
    if (list.count == 0) {
        cell.textLabel.text = @"（无）";
        cell.detailTextLabel.text = @"当前版本全部命中";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    NSString *name = list[indexPath.row];
    cell.textLabel.text = name;
    cell.selectionStyle = UITableViewCellSelectionStyleDefault;
    if (indexPath.section == 0) {
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld 处 hook 失效", (long)[DYYYCompat hookCountForClass:name]];
    } else {
        cell.detailTextLabel.text = @"运行时引用缺失";
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 3) {
        if (self.hiders.count == 0) {
            return;
        }
        NSDictionary<NSString *, NSString *> *item = self.hiders[indexPath.row];
        UIPasteboard.generalPasteboard.string =
            [NSString stringWithFormat:@"%@ -> %@", item[@"tag"], item[@"class"]];
        return;
    }
    if (indexPath.section == 2) {
        NSString *requested = [self.aliases.allKeys sortedArrayUsingSelector:@selector(compare:)][indexPath.row];
        UIPasteboard.generalPasteboard.string = [NSString stringWithFormat:@"%@ -> %@", requested, self.aliases[requested]];
        return;
    }
    NSArray<NSString *> *list = indexPath.section == 0 ? self.missingHook : self.missingRuntime;
    if (list.count == 0) {
        return;
    }
    UIPasteboard.generalPasteboard.string = list[indexPath.row];
}

@end
