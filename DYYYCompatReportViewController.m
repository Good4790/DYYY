#import "DYYYCompatReportViewController.h"
#import "DYYYCompat.h"
#import "DYYYViewHider.h"
#import "DYYYUtils.h"

// 配色与抖音 App 主题保持一致：取色来源是 AWEUIThemeManager（见 [DYYYUtils isDarkMode]），
// 数值沿用本插件「关于」「筛选」面板已在真机验证过的抖音配色，不使用 iOS 系统动态色。
static UIColor *DYYYReportBgColor(void) {
    return [DYYYUtils isDarkMode] ? [UIColor colorWithRed:22 / 255.0 green:24 / 255.0 blue:35 / 255.0 alpha:1.0]
                                  : [UIColor colorWithRed:242 / 255.0 green:242 / 255.0 blue:244 / 255.0 alpha:1.0];
}
static UIColor *DYYYReportCardColor(void) {
    return [DYYYUtils isDarkMode] ? [UIColor colorWithRed:31 / 255.0 green:32 / 255.0 blue:34 / 255.0 alpha:1.0]
                                  : [UIColor whiteColor];
}
static UIColor *DYYYReportPrimaryTextColor(void) {
    return [DYYYUtils isDarkMode] ? [UIColor colorWithRed:242 / 255.0 green:242 / 255.0 blue:244 / 255.0 alpha:1.0]
                                  : [UIColor colorWithRed:22 / 255.0 green:24 / 255.0 blue:35 / 255.0 alpha:1.0];
}
static UIColor *DYYYReportSecondaryTextColor(void) {
    return [DYYYUtils isDarkMode] ? [UIColor colorWithRed:242 / 255.0 green:242 / 255.0 blue:244 / 255.0 alpha:0.55]
                                  : [UIColor colorWithRed:22 / 255.0 green:24 / 255.0 blue:35 / 255.0 alpha:0.55];
}
static UIColor *DYYYReportHighlightColor(void) {
    return [DYYYUtils isDarkMode] ? [UIColor colorWithRed:42 / 255.0 green:42 / 255.0 blue:46 / 255.0 alpha:1.0]
                                  : [UIColor colorWithRed:242 / 255.0 green:242 / 255.0 blue:244 / 255.0 alpha:1.0];
}
static UIColor *DYYYReportAccentColor(void) {
    return [UIColor colorWithRed:254 / 255.0 green:44 / 255.0 blue:85 / 255.0 alpha:1.0];
}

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
    [DYYYCompatReportViewController styleNavigationBar:nav.navigationBar];
    [viewController presentViewController:nav animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];

    self.title = @"兼容性自检";
    self.view.backgroundColor = DYYYReportBgColor();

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

    self.summaryLabel = [[UILabel alloc] init];
    self.summaryLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.summaryLabel.numberOfLines = 0;
    self.summaryLabel.font = [UIFont systemFontOfSize:13];
    self.summaryLabel.textColor = DYYYReportSecondaryTextColor();

    self.tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleInsetGrouped];
    self.tableView.translatesAutoresizingMaskIntoConstraints = NO;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 44;
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = DYYYReportSecondaryTextColor();
    [self.view addSubview:self.tableView];

    UIView *summaryHeader = [[UIView alloc] initWithFrame:CGRectMake(0, 0, CGRectGetWidth(self.view.bounds), 0)];
    summaryHeader.backgroundColor = [UIColor clearColor];
    [summaryHeader addSubview:self.summaryLabel];
    [NSLayoutConstraint activateConstraints:@[
        [self.summaryLabel.topAnchor constraintEqualToAnchor:summaryHeader.topAnchor constant:12],
        [self.summaryLabel.leadingAnchor constraintEqualToAnchor:summaryHeader.leadingAnchor constant:16],
        [self.summaryLabel.trailingAnchor constraintEqualToAnchor:summaryHeader.trailingAnchor constant:-16],
        [self.summaryLabel.bottomAnchor constraintEqualToAnchor:summaryHeader.bottomAnchor constant:-12]
    ]];
    self.tableView.tableHeaderView = summaryHeader;
    [self applyTheme];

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

#pragma mark - 主题

+ (void)styleNavigationBar:(UINavigationBar *)bar {
    BOOL dark = [DYYYUtils isDarkMode];
    UIColor *barColor = dark ? [UIColor colorWithRed:22 / 255.0 green:24 / 255.0 blue:35 / 255.0 alpha:1.0] : [UIColor whiteColor];
    UIColor *titleColor = dark ? [UIColor colorWithRed:242 / 255.0 green:242 / 255.0 blue:244 / 255.0 alpha:1.0]
                               : [UIColor colorWithRed:22 / 255.0 green:24 / 255.0 blue:35 / 255.0 alpha:1.0];
    [bar setTranslucent:NO];
    bar.barStyle = dark ? UIBarStyleBlack : UIBarStyleDefault;
    bar.barTintColor = barColor;
    bar.tintColor = DYYYReportAccentColor();
    bar.titleTextAttributes = @{NSForegroundColorAttributeName : titleColor};
    if (@available(iOS 15.0, *)) {
        UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
        [appearance configureWithOpaqueBackground];
        appearance.backgroundColor = barColor;
        appearance.titleTextAttributes = @{NSForegroundColorAttributeName : titleColor};
        appearance.shadowColor = [UIColor clearColor];
        bar.standardAppearance = appearance;
        bar.scrollEdgeAppearance = appearance;
    }
}

- (void)applyTheme {
    BOOL dark = [DYYYUtils isDarkMode];
    self.view.backgroundColor = DYYYReportBgColor();
    self.tableView.backgroundColor = [UIColor clearColor];
    self.tableView.separatorColor = DYYYReportSecondaryTextColor();
    self.summaryLabel.textColor = DYYYReportSecondaryTextColor();
    [DYYYCompatReportViewController styleNavigationBar:self.navigationController.navigationBar];
    self.tableView.indicatorStyle = dark ? UIScrollViewIndicatorStyleWhite : UIScrollViewIndicatorStyleBlack;
    [self.tableView reloadData];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 抖音主题切换不经过 traitCollectionDidChange，回到本页时按当前主题重着色
    [self applyTheme];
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
    [self layoutSummaryHeader];
}

- (void)layoutSummaryHeader {
    UIView *header = self.tableView.tableHeaderView;
    if (!header) {
        return;
    }
    CGFloat width = CGRectGetWidth(self.tableView.bounds);
    if (width <= 0) {
        return;
    }
    CGSize fit = [header systemLayoutSizeFittingSize:CGSizeMake(width, 0)
                         withHorizontalFittingPriority:UILayoutPriorityRequired
                               verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    if (fabs(header.frame.size.height - fit.height) > 0.5) {
        header.frame = CGRectMake(0, 0, width, fit.height);
        self.tableView.tableHeaderView = header;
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

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return section == 0 ? 48 : UITableViewAutomaticDimension;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return UITableViewAutomaticDimension;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    NSString *title = [self tableView:tableView titleForHeaderInSection:section];
    UILabel *label = [[UILabel alloc] init];
    label.text = title;
    label.numberOfLines = 0;
    label.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    label.textColor = DYYYReportSecondaryTextColor();
    return label;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    NSString *title = [self tableView:tableView titleForFooterInSection:section];
    UILabel *label = [[UILabel alloc] init];
    label.text = title;
    label.numberOfLines = 0;
    label.font = [UIFont systemFontOfSize:12];
    label.textColor = DYYYReportSecondaryTextColor();
    return label;
}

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
    }

    cell.backgroundColor = DYYYReportCardColor();
    cell.textLabel.textColor = DYYYReportPrimaryTextColor();
    cell.detailTextLabel.textColor = DYYYReportSecondaryTextColor();
    UIView *highlight = [[UIView alloc] init];
    highlight.backgroundColor = DYYYReportHighlightColor();
    cell.selectedBackgroundView = highlight;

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
            cell.textLabel.textColor = DYYYReportSecondaryTextColor();
            cell.detailTextLabel.text = @"当前版本无可挂载替代";
        } else {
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
