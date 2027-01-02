# CHANGELOG

## 3.0.2-15（评论「展开N条回复」小黑块，2026-12-30）

版本号按要求固定为 3.0.2-15，后续修都在同一版本号与同一文件名上覆盖重建。

### 现象

评论区每行下面的「展开1条回复 / 展开3条回复」右侧有一个小黑块；**滑动时时有时无**。

### 根因

- `AWECommentPanelListSwiftImpl.CommentBaseFooterView` 里，按钮的 `UIButtonLabel` 带 ~0.09 不透明度的黑底，
  按钮自身/容器还可能再叠一层；0.09 的黑压在评论区毛玻璃上就是那个模糊小块。
- 旧实现两处漏：①只在毛玻璃开关打开时才清；②只清 alpha ≥0.99 的实色，0.09 被跳过。
- 时有时无：这行是**复用**的，底色常在"配置/复用之后"才重新设上，只在 `layoutSubviews` 清一次就会漏。

### 修复

1. `DYYYClearTranslucentBackgrounds()` 递归两层，`backgroundColor` / `layer.backgroundColor` 只要有
   任何不透明度（>0.005）就清成透明，并把 `opaque` / `layer.opaque` 关掉（不透明层配透明底会渲染成纯黑）。
2. 不再依赖 `DYYYEnableCommentBlur`。
3. `DYYYClearFooterSoon()`：清到东西就再挂一次**下一帧补清**，覆盖"复用后重新设底色"；
   已经干净则不排队，避免滚动时每帧堆任务。
4. 同时挂 `layoutSubviews` 与 `didMoveToWindow` 两个时机。


## 3.0.2-13（接管页码换算，2026-12-30）

基线：3.0.2-12。真机探针（`DYYY 3.0.2-12 build`）在减速中抓到：

```
req=13627.6 off=13627.7 dec=1 anim=0 why=4
row=15 cellY=12780.0 cellH=852.0 n=2
```

### 根因：App 用「页号 × 旧步长」的**绝对值**设偏移

- 所有请求值都是 `k×769`（3076=4×769、5383=7×769、6921=9×769、9997=13×769…），是绝对页位，不是相对增量。
- 我们把它改写成 `k×852` 之后，App 下一次单页推进仍请求 `(k+1)×769`，例如 15 页时请求 `16×769=12304`，
  **比当前偏移 12780 还小** → UIKit 只能往回滚 → 正是"视频掉下来 / 不跟手"。
- 结论：事后改写偏移这条路天生带着这种回退，判据再怎么调都躲不掉。

### 修复

接管 App 自己的「页码 ↔ 偏移」换算，让它的输出本来就是屏高网格：

- `cellHeightAtIndex:` → 返屏高；
- `contentOffsetYForCellAtIndex:` / `contentOffsetYForCellAtIndexPath:` → 返 `页号×屏高`；
- `indexForContentOffsetY:` → 返 `round(y/屏高)`。

安装方式（`DYYYInstallDetailIndexMath()`，启动 1 秒后后台执行）：
只遍历候选类（`AWEAwemeDetailTableViewController` / `AWEDetailFeedScrollDelegateContainer` /
`AWEAwemeDetailCellManager` / `AWEDetailAwemeListDataController` / `AWEDetailFeedListContainer` /
`AWEAwemeDetailTableView` / `AWEAwemeDetailCellViewController` / `AWEDetailAwemeListSectionController`），
用 `class_copyMethodList` **只认类自己实现的方法**再 `class_replaceMethod`（不碰父类），
原 IMP 存入槽表；全屏开关关闭时回落调用原实现。

探针新增 `indexMathHits=N`：**N>0 才说明真的接管到了**。

### 原有偏移改写保留为保险网

命中屏高网格的值（err≤0.5）原样保留，不再改动。


## 3.0.2-8（页号映射修正——漂移的真正原因，2026-12-30）

基线：3.0.2-7 诊断版。真机探针回传（iPhone 14 Pro / 抖音 41.7.0）：

```
req=23004.0 off=23004.0 size=37488.0 fh=852.0 tab=83.0
row=27 cellY=23004.0 cellH=852.0 n=1
set 16149→16188 / 16918→17040 / 17687→17892 / 18456→18744 / 19225→19596 / 20763→20448
```

### 根因（一句话：页号算错了）

- 屏高 852、底栏 83 → **旧步长 769**；行高已被改成 852。
- App 的落位请求都是旧步长的整数倍：`16149 = 21×769`、`16918 = 22×769`、……、`20763 = 27×769`。
- 3.0.2-6 的判据第一段是"离最近屏高边界 ≤0.45 屏高就归该页"，而 `21×769=16149` 离 `19×852=16188` 只差 **39pt**，
  于是页号 21 被算成 19 —— 每页少走约 2×83，**越刷偏得越多**，正是"慢慢往上跑"。
- 偏移比应有值小，视口一直落在前一两页上，看着像"播的是下一个视频"；偶尔某页恰好被吸对就"弹回来"。

### 修复

`DYYYSnapDetailOffsetY()` 改成**两种候选取更贴合的那个**：

1. `kSmall = round(y/769)`，误差 `errSmall`；2. `kFull = round(y/852)`，误差 `errFull`；
3. **errSmall 命中且比 errFull 更紧时，优先按旧步长反推页号**，再换算成 `kSmall×852`；
4. 否则才用"靠近屏高边界"（≤0.2 屏高）作为判据；
5. 都不贴合（两页正中间、动画中间态）→ 原值不动。

实测值重算（新逻辑）：16149→17892(21页)、16918→18744(22)、17687→19596(23)、18456→20448(24)、19225→21300(25)、20763→23004(27)，
与探针最终态 `req=23004=27×852`、`cellY=23004`、`size=37488=44×852` 完全一致。

### 探针

保留诊断 HUD（`DYYYDetailProbe`），10 秒后淡到 0.12 不挡画面，长按可复制。


## 3.0.2-6（按屏高硬对齐详情页几何，2026-12-30）

基线：3.0.2-5。用户反馈：连续刷几个视频后开始抬高，一个底栏 → 两个 → 三个，到顶直接跳到另一个视频；
每次都是"闪一下回正"。

### 根因：两个步长并存 + 修正判据接不住大页码

- cell 高度已被改成屏高（956），但 App 自己的翻页落位仍按旧步长（873）；
- 3.0.2-5 的修正只在"偏移落在 n×873 ±8pt"时生效，App 给的值带自身补偿（不是标准差），大多不命中 → 继续漂移；
- 漂到第 6 页时偏移 = 6×873 = 5238，离最近的屏高边界（5×956=4780 / 6×956=5736）都差 458/498，
  超过半页 → 归一到错误页 → "到顶跳另一个视频"；
- 偶尔命中判据时一次性吸回 → 用户看到"闪一下回正"。

### 修复（四个出口一起对齐，全部只在全屏开关打开时生效）

1. `AWEAwemeDetailTableView -rectForRowAtIndexPath:`：直接返回 `行号×屏高 / 行高=屏高`。
   UIKit 摆 cell 只认这个矩形，行高链路上游被缓存值覆盖也不影响。
2. `-setContentSize:`：若 App 用旧步长设了 `N×873`（整数倍，误差 ≤0.5），归一到 `N×屏高`，
   否则最后一页永远够不到。
3. `DYYYSnapDetailOffsetY()` 两段判据：①靠近某页边界（±0.45 屏高）→ 归一该页；
   ②否则按旧步长反推页号，若正好是旧步长整数倍 → 归一到同一页的屏高位置（专门接住第 6 页以后的 5238 这类值）。
4. 偏移改写仍在 `setContentOffset:`（拖动/减速中跳过）与 `setContentOffset:animated:`（无条件）两处，
   `layoutSubviews` 末尾幂等兜底一次。

### 真机验证点

- 连刷 8–10 个视频：是否还会逐页抬高、是否到顶跳视频。
- 每次落位后画面是否完整铺满，底部不露下一段。
- 手滑到两页中间再松手：应吸附到就近一页，不跳。


## 3.0.2-5（修"底部露出下一段视频再复原"，2026-12-30）

基线：3.0.2-4。用户更精确地描述了残留现象：从个人主页点开作品，**底部先露出下一个视频的一段**，
闪一下又复原到当前展开的视频，观感像"视频放大慢了一拍"。

### 根因（不是放大慢，是视口整体上移了一个底栏）

全屏后行高已被提到屏高（956），但 App 内部还留着旧步长（屏高−底栏 = 873）：
打开/切页时先按 `n×873` 设 `contentOffset`，而 cell 已按 `n×956` 摆好。
于是视口整体上移 83pt，底部 83pt 正好是下一条 cell 的顶部 —— 用户看到的就是"底部显示下一个视频"，
下一帧被纠正回 `n×956` 就是那一下"闪回去"。本质与 4.0.0 之前的"切主页先抬升半屏一帧"同源：
**换过步长的页面，所有进出这个值的地方都得跟着换。**

### 修复

1. 新增 `DYYYSnapDetailOffsetY()`：只对"落在 `n×(屏高−底栏)` 附近 8pt"的偏移改写为 `n×屏高`，自由滚动不受影响。
2. `AWEAwemeDetailTableView` 新增 `setContentOffset:`（拖动/减速中跳过）与
   `setContentOffset:animated:`（App 发起的落位动画，无条件改写）两个入口。
3. `layoutSubviews` 兜底里再幂等纠一次；拉满表高的 frame 赋值改用
   `CATransaction setDisableActions:YES` + `UIView performWithoutAnimation:`，避免被包进 App 的动画事务里变成 0.25s 的"拉伸感"。

### 真机验证点

- 主页点开作品：底部是否还会露下一段视频。
- 详情页内上滑/下滑切视频：落位是否准（不再每页差 83pt），且不抖。
- 手动慢慢拖到两页之间再松手：应由 UIKit 正常吸附，不出现跳变。


## 3.0.2-4（精修"主页点开作品视频闪一下"，2026-12-30）

基线：3.0.2-3。场景（用户确认）：**全屏模式开启**，从个人主页点开作品进详情页，视频画面闪一下。

### 现象归因

详情页首个 `layoutSubviews` 里，播放器 `contentView` 的高度是按 `父视图高度 - 底栏高度`（如 956-83=873）摆的，
**第二次** layout 才被插件拉到满屏（956）。于是用户先看到一帧"矮一截的视频"，随即跳一下 —— 就是他说的"闪一下"。
而这一次 layout 发生在 push 转场**结束之后**，画面已经静止，所以这 83pt 的跳动完全可见。

同类问题在个人主页还有一处：作品图 y 偏移写成了 `frame.origin.y += gCurrentTabBarHeight`，
`AWEStoryContainerCollectionView -layoutSubviews` 每次布局都会进来，等于每帧往下叠一份底栏高度。

### 修复

1. `AWEDPlayerFeedPlayerViewController` / `AWEDPlayerViewController_Merge` 的 `viewDidLayoutSubviews`：
   父高改用 `MAX(contentView.superview.frame.size.height, self.view.bounds.size.height)`。
   首个 layout 时父容器的 frame 往往还没定到最终高度（873），取根视图高度（956）就能**第一帧就算对**，
   纠正落在转场动画里，肉眼不可见；比较改 `fabs(...) < 0.5`，避免浮点相等判断漏掉。
2. 这两处 + 主页作品图的 frame 赋值统一用 `CATransaction setDisableActions:YES` 包住，不产生隐式动画插值。
3. 主页作品图偏移改为「首次布局记基准 y → 目标 y = 基准 + 底栏高度」的绝对定位，幂等，不再累积。

### 真机验证点

- 全屏开关开/关两种状态下各点开一次主页作品，看首帧是否还有跳动。
- 主页上下滑动几个来回，作品图 y 是否稳定（旧版会越滑越往下）。
- 详情页内上滑切下一个视频，画面是否仍稳定。


## 3.0.2-3（修复启动看门狗，2026-12-30）

基线：3.0.2-2。用户真机（iPhone 14 Pro / iOS 16.1.2 / 抖音 41.7.0）装上 3.0.2-2 后启动被系统杀掉。

### 崩溃特征

```
Exception: EXC_CRASH (SIGKILL)  code 0x8BADF00D
Reason: process-launch watchdog transgression: 20.00 seconds
Culprit: DYYY.dylib
Thread 0: __psynch_cvwait → WAITING_FOR_ANOTHER_THREAD_TO_FINISH_CALLING_+initialize
          → realizeAllClasses() → objc_getClassList
          → DYYY.dylib (dispatch_once) → %ctor → dyld initializer
```

### 根因

`DYYYCompat` 的类名兜底索引用 `objc_getClassList(NULL, 0)` 建，而这个 API 会调 `realizeAllClasses()`，
把进程内所有未实化的类一次性初始化（含 Swift / CoreAudioKit 这类带慢 `+initialize` 的）。
它被 `%ctor`(dyld 初始化栈内) → `resolveClass:` → `dispatch_once` 触发：
主线程在启动阶段就被这条链拖住，同时别的线程还在跑 `+initialize`，两边互等，20 秒后看门狗 SIGKILL。
3.0.2-2 新加的 `DYYYInstallAdaptiveHiders()` 在 `%ctor` 里同步调 `resolveClass:`，正好踩中这条链。

### 修复

1. **索引改用 `objc_copyClassNamesForImage`**（按 image 枚举类名，只读字符串、不初始化类），
   索引里只存「名字 → 真实名字」，真正取类时才 `objc_getClass` 单个按需实化。
   产物已复核：`objc_getClassList` 引用为 0。
2. **自适应挂载延后 1 秒到后台队列**（`QOS_CLASS_UTILITY`）执行，不在 dyld 初始化栈内取类、也不占主线程。
3. **兼容扫描延后 3 秒**再跑，避免启动关键路径上和 `+initialize` 抢锁。

### 构建

`REV=3 bash tools/build_deb.sh` → `packages/com.huami.dyyy_3.0.2-3_iphoneos-arm64e.deb`（569 KB，universal arm64+arm64e，ldid 已签名）

---

## 3.0.2-2（41.7.0 适配版，2026-12-30）

基线：3.0.2-1。版本号继续沿用 3.0.2，deb 走 `-2` 修订号。

### 41.7.0 实测结论（离线解析 AwemeCore 1.01 GB / 135,314 个类）

- hook 类 275 个：261 命中，13 个在 41.7.0 已被删除/改名（另有 1 个是极速版 `DOUYINLite` 命名空间）
- hook 方法 498 个：仅 7 个真缺失，其中 4 个随已删除的类一起消失
- 之前统计里 36 个"缺失选择子"中 29 个是插件自己 `%new` 的方法，与宿主无关（解析器曾把多行签名截断成一段，已修）

### 变更

1. **新增 `DYYYViewHider`（运行时自适应挂载）**：老装饰视图类被删后，不再硬改 `%hook`
   猜类名，而是在 `%ctor` 里按候选表逐个校验后挂载，三条门槛：
   - 类必须存在（走 `DYYYCompat` 的别名兜底）
   - 必须是 `UIView` 子类（过滤 `Component` / DTO 这类同名候选）
   - 必须**自己**实现 `layoutSubviews`（继承来的不能挂，否则 `MSHook` 会改到父类，等于全 App 的 UIView 都被动）

   已接入 8 项：好友头像气泡、文案区垂直偏移、强提醒分享卡片、底部渐变遮罩、直播榜单入口、
   直播带货弹层、直播进房动效、激励挂件。每项只作用于该视图自身，且仍受原开关控制。
2. **报告页第四段「版本自适应绑定」**：逐项显示「功能 → 实际绑定的类」或「当前版本无可挂载替代」，
   可复制全文一并带上。`DYYYCompat reportText` 同步增加第四节。
3. **明确标注暂不适配的 5 项**：弹幕显示开关、暂停页联想词、开屏广告配件、招财猫 Banner、
   评论输入框背景 —— 它们的挂载点不是 `layoutSubviews`（`init`/`setAlpha:`/自定义方法），
   44.7.0 里对应类已消失、又无法在不猜类名的前提下安全改挂，故只在报告里标注为不可用。

### 构建

- `REV=2 bash tools/build_deb.sh`（Linux 无 roothide scheme：make → llvm-lipo → ldid -S → 自写 control → dpkg-deb -Zxz --root-owner-group）
- 产物 `packages/com.huami.dyyy_3.0.2-2_iphoneos-arm64e.deb`（569 KB，universal arm64+arm64e，ldid 已签名）

### 待验证（需要真机）

- 8 项自适应挂载在 41.7.0 上实际绑到了哪个类 → 看设置页「兼容性自检 → 第四段」
- 若某项显示 `-`，说明候选类在该版本也不存在，需要拿新版本再做一次类清单才能补

## 3.0.2-1（加固版，2026-12-30）

基线：上游 `huami1314/DYYY` 3.0.2（main `9f35660`），版本号保持 3.0.2，deb 走 `-1` 修订号。

### 为什么要加固

DYYY 依赖 275 个 hook 目标类 + 67 个只在 `NSClassFromString` / `objc_getClass` / `%c()` 里出现的类。
Logos 的 `%hook` 在类不存在时**不报错、不崩溃、直接静默失效**，抖音升级后用户只看到"功能没了"，
排查要靠人肉翻 26k 行源码。加固版把这件事变成可见、可复制、可复测。

### 变更

1. **启动自检 `DYYYCompat`**：`%ctor` 里后台扫一遍全部依赖类（清单由 `tools/gen_manifest_header.py`
   从 `deps-manifest.json` 生成进 `DYYYCompatManifest.h`），结果写 `NSUserDefaults`，跨启动保留。
2. **报告页 `DYYYCompatReportViewController`**：设置页新增「兼容性自检」分区，两行入口
   「适配自检报告」/「重新检测」。报告分三段：缺失 hook 目标（带该类被 hook 的方法数）、
   缺失运行时引用类、别名兜底命中；右上角可复制全文。
3. **类解析兜底**：源码里 `objc_getClass("X")` 统一换成 `DYYYClassC("X")`。
   解析顺序：精确名 → 去模块前缀 → 同名简单名索引；命中时校验名字必须一致（全名相同或以 `.简单名` 结尾），
   避免不同模块同名类被误挂；每次兜底都记进报告第三段。
4. **性能短路**：全局 `UIView` 的 `setFrame:` / `setBackgroundColor:` / `layoutSubviews`
   在相关开关（全屏 / 评论毛玻璃）全关时直接走原实现，省掉此前**无条件**的响应链遍历。
5. **构建工具**（`tools/`）：`extract_deps.py`（抽依赖清单）、`gen_manifest_header.py`（生成自检清单头）、
   `diff_for_version.py`（与目标版本 dump 做类/方法 diff）、`build_deb.sh`（Linux 打包）、
   `dump_macho_objc.py`（纯 Python 离线解析 Mach-O 的 ObjC 类/选择子，产物只有几十 KB，免传整包 ipa）、
   `frida_dump_classes.js`（设备内运行时枚举，免砸壳）。

### 构建与产物

- 云主机 clang 11 没有 compiler-rt：会缺 `___isOSVersionAtLeast`。用 `tools/compat_builtins.m`
  补齐，只在本地通过 `Makefile.local` 的 `DYYY_EXTRA_FILES` 挂入，macOS / CI 构建不含该文件。
  `Makefile` 为此加了一个 `$(DYYY_EXTRA_FILES)` 占位。
- 产物：`com.huami.dyyy_3.0.2-1_iphoneos-arm64e.deb`，universal（arm64 + arm64e），`ldid -S` 签名，
  目录结构与上游包一致（`Library/MobileSubstrate/DynamicLibraries/{DYYY.dylib,DYYY.plist}`）。

### 待真机验证

- 设置页「兼容性自检」两行是否正常显示、报告页三段是否正确渲染、复制是否可用。
- 别名兜底是否在当前版本命中（报告第三段非空即说明有类改名被救回）。
- 短路后「全屏」「评论毛玻璃」开关打开时，行为是否与原版一致。

## 3.0.2-15 回退与盘底（2026-12-31）

**回退**：源码回到 `9244e7c`「评论展开回复小黑块含复用场景」，即评论区折叠小黑块修复成功的那一版。之后 14~25 号"首页全屏/去底栏"改动全部撤出（原改动保存在分支 `backup-feed-geometry-wip`，未删除）。

原因（三份真机日志）：`beginUpdates/endUpdates`（3:19）、`reloadRowsAtIndexPaths`（3:53）、改表/cell frame + 每帧改颜色（4:26）分别把主线程卡进 scene-update / process-exit watchdog。"切换全屏时重排信息流"这条路线在本机不可行。

**盘底与清理**：
- 设置读取加缓存（`DYYYReadBoolSetting` 等 + 1s 快照 + 变更通知失效），370 处 `DYYYGetBool` 不再每次直读 `NSUserDefaults`（其中不少在每帧路径）。
- 详情页诊断探针：开关走缓存、日志先判开关，避免每帧 `stringWithFormat`。
- `DYYYBoldTimestamp`（评论时间加粗）补上两套设置界面的开关，此前有代码无入口。
- `DYYY.xm` 484 处制表符统一为 4 空格；`make clean && make` 零 warning。
- 输出 `docs/源码盘点-3.0.2-15.md`（模块/缺口/规范/`%hook` 索引）。

### 追加：切换全屏后第一/二条视频"抬升"（2026-12-31）

**现象**：回退版上，切换首页全屏（关→开、开→关都发生）后，当前第一条视频位置偏上/偏下，偶尔连带第二条，滑动一次后自行回正。

**定位**：`%hook AWEFeedTableView -layoutSubviews` 里 `setFrame:` 是无条件执行的——即使目标高度与当前高度完全相同也会写一次。`setFrame:` 会把 superview 标脏，于是变成「layoutSubviews → setFrame → superview 重新布局 → 再进 layoutSubviews」的常驻回环。表格被持续标脏，可见 cell 在行高/表高两种基准之间反复落位，表现就是切换后一两条错位、滑一下才对；重时主线程一直退不出布局，与 4:26 的 `process-exit` watchdog 同源。

**改动（仅一处）**：
- `AWEFeedTableView -layoutSubviews` 增加"值没变就不写"守卫：先算目标高度（全屏=父视图高；非全屏=父视图高-底栏高），`fabs(当前-目标) <= 0.5` 直接 return；真正要改时用 `CATransaction` 关动画。全屏关闭且底栏高未知、或刘海屏无底栏安全区时同样直接 return。
- 不新增任何重排调用（不 `reloadRows`、不 `beginUpdates`、不改 cell.frame、不做行高接管），保持回退版的信息流几何不变。

**为什么不再动 cell**：已有三次 watchdog 证明"切换时重建可见 cell"在本机不可行。本轮只消除回环本身，让表格高度切换变成一次性的、幂等的写。

### 追加二：首页全屏开关改为「只改外观」（2026-12-31，用户选定方向）

**真机现象**：不切换时正常；开→关、关→开任一方向切换后，视频画面被顶到上半屏，下方整片纯深灰（IMG_2425）。

**结论**：只要开关改变信息流几何，可见的旧 cell 就必然带着旧基准渲染，而重建 cell 的三条路（`reloadRows` / `beginUpdates` / 改 `cell.frame`）在本机都已触发过 watchdog。所以按用户选择，**首页全屏不再改任何几何**。

**改动（三处 + 一个判据函数）**：
- 新增 `DYYYIsInHomeFeedView(view)`：沿 superview 链最多 12 层找 `AWEFeedTableView`，作为"是否首页信息流"的判据。
- `AWEFeedTableView -layoutSubviews`：高度恒为「父容器高 - 底栏高」（原生值），不再看开关；保留"值没变就不写"的幂等守卫。
- `AWEPlayInteractionViewController -viewDidLayoutSubviews`：首页信息流里直接返回，交互层（文案/按钮容器）保持原生整屏高度，不再按开关加减底栏。
- `AWEDPlayerFeedPlayerViewController` / `AWEDPlayerViewController_Merge` 的 `contentView` 拉伸：首页信息流里跳过（原来会把画面层拉到 852，而表格仍是 769，二者打架）。

**代价**：开启全屏时视频画面不再向上增高一条底栏；开关只影响底栏外观（背景/图标）。**收益**：切换不再触发任何重排，抬升、半屏、灰条、卡死从结构上不可能再出现。

### 追加三：按 2Vrkswz/DYYY_Re 的实现重做首页全屏（2026-12-31）

**上一版的错**：为了绝对稳定，把全屏开关退化成"只改底栏外观"，结果功能等于失效（不开全屏、底栏也不透明）。根因是参考实现里"全屏"从来不是靠一层外观凑出来的。

**参考实现的原理（2Vrkswz/DYYY_Re，已读源码确认）**：

1. **行高源接管**：`AWEFeedTableViewController` 的 `tableViewBottomInsetForAllPlatform`（→0）、`cellHeight`、`tableView:heightForRowAtIndexPath:`、`smartSlidePageSnapCellHeightForIndex:`（→屏高）在开关打开时统一返回整屏高。行列基准从"数据源"这一层就变成 852，新建 cell 天生 852。
2. **表高跟随**：`AWEFeedTableView -setFrame:` 与 `-layoutSubviews` 只把"少一条底栏"(769)的框补成 852，其它（半屏/弹窗/横屏）放行；全屏关闭时走「父容器高 - 底栏高」回到原生。
3. **一次性对齐**：`DYYYRestoreFullScreenFeedTableIfNeeded` 在 `applyTableViewLayoutForAllPlatform` / `viewWillAppear` / `viewDidAppear` 时检查"表还是 769 或可见 cell 还是 769"，命中就补表高 + `beginUpdates/endUpdates` 让老 cell 用新行高重排 + 把 offset 落到 `row × 屏高`。**只在几何不一致时执行一次**，不是每帧。
4. **底栏透明是"拦"出来的**：`selectedItemTypeShouldShouldTabBarBackgroundColorFill` 返回 NO、`setTabBarBackgroundColorFill:animated:`（含 fromStack 变体）把 fill 强制成 NO、`AWETabBarSkinContainerView -setHidden:` 拒绝取消隐藏；外加把 `AWENormalModeTabBar` 自身 `backgroundColor`、各类 BarBackground/Blur/Gradient 子视图的底色清空、分割线隐藏。

**本轮改动**：上述 1~4 全部移植，判据换成本仓库的 `DYYYIsInDetailVideoPage` / `DYYYIsPortraitScreenAndView`（详情页、主页、直播、POI 半屏一律不套首页全屏）。同时撤掉上一版加的两处"首页不改几何"守卫（交互层高度、播放器 contentView），让它们重新按开关生效——现在行高源已经是 852，这两处和表格不再打架。

**与上一轮 watchdog 的关系**：之前炸是因为"只改表高不改行高源"，表 852、行 769 长期混排，`endUpdates` 时被迫按两种基准反复重排。现在行高源先行接管，`endUpdates` 只是把老 cell 从 769 统一到 852 的一次性动作。

### 追加四：全屏开关「双向」对齐（2026-12-31）

**真机现象**：开→关 切换后视频被顶到上半屏、下面整片灰（IMG_2426）；关→开 方向上一版已修。

**根因**：`heightForRowAtIndexPath:` / `cellHeight` 的返回值变了，但 UIKit 不会因此丢弃行高缓存。关掉全屏时表高立刻回到 769（`AWEFeedTableView -layoutSubviews` 的非全屏分支），可见 cell 仍是 852 → 被表格裁掉一截，视觉上就是视频上顶、下方露灰。参考仓库的 `DYYYRestoreFullScreenFeedTableIfNeeded` 前面有 `if (!DYYYGetBool(@"DYYYEnableFullScreen")) return;`，只处理"开"的方向，关的方向它没兜（所以我们之前也没兜）。

**改动**：
- 把单向补高换成双向对齐 `DYYYReconcileFeedRowHeight(feedVC)`：目标行高 = 全屏 ? 屏高 : 屏高-底栏；只在表高/cell 高确实停在"另一种基准"时动手（半屏、弹窗、自定义尺寸一律放行）；动手时先按旧基准算出当前页号，改表高 + `beginUpdates/endUpdates` 让老 cell 按新基准重排，再把 offset 落到 `页号 × 新基准`。
- 触发点：`applyTableViewLayoutForAllPlatform` / `viewWillAppear` / `viewDidAppear`（沿用），**新增** `NSUserDefaultsDidChangeNotification` 观察者：开关一改（0.25s 后、0.4s 节流）递归找窗口中在显示的首页信息流 VC 并对齐一次——在设置面板里切换也能立刻纠正，不必等重新进首页。
- 播放器画面层补上"收回"分支：全屏关闭且父容器已回到 769 时，把之前被拉到 852 的 `contentView` 收回去（宿主自己不会收）。

### 追加五：开启=全面接管，关闭=交回宿主重建（2026-12-31，按用户思路）

**用户思路**：开启首页全屏后全面接管（含底栏缓存、主页视频下那条底栏黑块）；关闭后全面放开对播放器的修改，让它回到抖音原生控制，不再靠"改几何去补抬高"。

**可行性结论**：思路成立，但有一个硬限制——**内存里已经按 852 建好的表格行高、cell 内部画面层，不会因为我们"放开"就自己回到 769**。宿主只在自己重建 cell 时才会用新基准。所以"放开"必须配一个"让宿主重建当前屏"的动作，否则关掉后必然留着旧几何（就是 83pt 抬高）。

**本版落地**：
- 开启方向保持上一版（行高源接管 + 表高跟随 + 一次性对齐 + 底栏透明拦截）。底栏透明现在由 `selectedItemTypeShouldShouldTabBarBackgroundColorFill` / `setTabBarBackgroundColorFill:`（含 fromStack）/ `AWETabBarSkinContainerView -setHidden:` 全程拦住，宿主刷不回实心底。
- 关闭方向改成 `DYYYReleaseFeedTableToNative()`：先判断表格/可见 cell 是否还停在 852；**有残留才**把表高放回 769 并 `reloadData` 让宿主按原生基准重建行，随后把偏移落回同一页；没有残留就只放回表高，不重建。
- 开关变化统一由 `DYYYHandleAllFeedModes()` 分派：开→对齐，关→释放；触发点包括开关写入（`NSUserDefaultsDidChangeNotification`，0.30s 延时 + 0.4s 节流）、`applyTableViewLayoutForAllPlatform`、`viewWillAppear`、`viewDidAppear`（+0.15s 再兜一次）。

**代价（如实记录）**：关闭全屏的那一下，当前页会被宿主重建一次，视频可能重载/闪一下。这是"回归原生"的必然代价；换来的是一条干净规则：**全屏期间的一切几何都由我们负责，关掉之后一条都不留**。

### 追加六：回到上游 huami 思路 + 41.7.0 核对（2026-12-31）

按用户要求，放弃"接管行高源 + 重建"的重方案，回到上游 3.0.2 的最小几何，并只修上游自身的两个缺陷：

1. **表高变化后补一次行高失效**（上游缺）：`dyyy_invalidateRowHeightsFrom:to:` 做 `beginUpdates/endUpdates` + 偏移落回 `页号 × 新表高`；仅在表高真的变化时触发一次，拖动/减速中不动。
2. **`AWEConcernCellLastView` 累加漂移修掉**（上游 bug）：从"每次布局再减一个底栏"改成"按已应用偏移记账、只补差额"，关掉开关自动加回来。
3. 画面层补"收回"分支；底栏透明继续按方法拦截；全屏时提升当前页 cell 的 `layer.zPosition`，避免底部露下一条。

核对文档见 `docs/首页全屏-41.7.0核对.md`（类与选择子在 41.7.0 的命中表）。

### 追加七：切换后"前几个视频必抬升"——预加载残留（2026-12-31）

**判断**：是预加载/复用池的问题。抖音会把后面几条的 cell 和播放器提前建好；切换开关时，
表格行高和这些已建对象的基准不一致，而它们的 `viewDidLayoutSubviews` 早就跑完了，
切换后不会因为"开关变了"再跑一次，所以恰好是"前几个"错位，滑过这一段之后新出池的 cell 才是对的。

**改动（只加归一，不改几何）**：
- 新增 `DYYYNormalizePlayerSurfaceInCellView(cellView)`：从 cell 沿 `firstAvailableViewControllerFromView:` → `parentViewController` 最多 5 层找
  `AWEDPlayerFeedPlayerViewController` / `AWEDPlayerViewController_Merge`，按当前模式把它的 `contentView` 高度归一
  （全屏：`parent - 底栏`→`parent`，`parent - 2×底栏`→`parent - 底栏`；关全屏：`parent < 屏高` 且当前仍是屏高 → 收回 `parent`）。
  幂等：差值 ≤0.5 不写；全程 `CATransaction` 关动画。
- 挂载点：`AWEFeedViewCell` 与 `AWEFeedTableViewCell` 的 `-layoutSubviews`、`-didMoveToWindow`，以及 `AWEFeedViewCell -setModel:`
  —— 预加载池里的 cell 无论何时被复用/挂上窗口，都会按当前模式校一次，不再依赖"VC 恰好重跑布局"。
- 表格侧仍保留上一版的"表高变化 → 一次性行高失效 + 偏移归整"。

### 追加八：两个方向统一走"一次性重建"（2026-12-31）

**真机现象**：开→关 后很多条视频抬升一个底栏，很少正常；关→开 后视频下降(852-769)/2 = 41.5（半个底栏），刷几条后恢复。

**读数**：41.5 正好是两个基准差的**一半**，说明那条视频是在 852 的容器里按 769 的高度**居中**摆放（上下各差 41.5）。所以问题不是"某个字段没更新"，而是 **cell 内部布局整体停留在旧基准**：可见 cell、复用池里的预加载 cell、以及它们内部居中摆放的画面层，三者都没被拉到新基准。上一版的"归一"只能修正我们认识的那一个 contentView，修不到所有内部层。

**改动**：`dyyy_invalidateRowHeightsFrom:to:` 从"endUpdates + 偏移"改成"**reloadData + 偏移**"，两个方向都走同一条路：
- 只有表高真的变化时才触发一次；拖动/减速中不动；
- `reloadData` 会把可见 cell 与复用池里按旧基准建好的 cell 一起丢掉，全部按新表高重新出生；
- 偏移按"旧基准下的页号 × 新基准"设置，并在 0.05s 后再兜一次（宿主 reload 后会自己动一次 contentOffset）。

**代价**：切换开关的那一下，当前页会重建一次（视频重载/闪一下）。这是把"可见 + 预加载 + 内部布局"一次性拉齐的唯一可靠手段。

### 追加九：切换时丢弃预加载池 + 偏移只按宿主行高重算（2026-12-31）

**用户现象**：开→关后**很多条**视频抬升一个底栏，很少正常；关→开后抬到半屏，刷几条后自己恢复。

**定位**：旧版切换时用**表高**重算偏移（`页号 × 新表高`）。但宿主真正的分页网格是**行高**：行高不随表高变，偏移却被按表高改写，于是每页多/少 83pt，第 0 页永远正常、越往后越歪 —— 正好对应"很多条抬升、很少正常"，也对应"刷几条后自己恢复"（宿主重排时又按自己的网格snap回去）。

**改动**：
1. `dyyy_invalidateRowHeightsFrom:to:` 改为 `DYYYHostRowHeightForRow()` 向宿主 `tableView:heightForRowAtIndexPath:` 现问当前页行高；
   重建前问一次、重建后问一次，偏移只按**行高**落页；行高没变就一个像素都不动。
2. 新增 `DYYYDropFeedPreload()`：切换时先取消预加载任务/清空预加载池（在 feedVC、table、delegate/datasource 上试 `cancelPreloadCellAndVideo`、`cancelPreloadDouyinAwemes`、`cancelPreloadFeedVideoContent`、`cancelPreloadFeedUnreadVideoContent`、`cancelPreload`、`clearPreload`、`cancelAllPreload`，再对名字含 FeedPreload/PreloadFeed/CellPreload/PreloadCell/VideoPreload 且带 `sharedInstance/sharedManager/defaultManager` 的单例做同样调用），全部 `respondsToSelector` + `@try` 双重守卫；扫描类表用 `dispatch_once` 只做一次。
3. 重建后再对 `visibleCells` 跑一次 `DYYYNormalizePlayerSurfaceInCellView` 并重新提层。

### 追加十：行高源与表高同源 + 画面层钉到容器原点（2026-12-31）

**用户实测（上一版）**：开→关后第 3、4 条抬到**半屏以上**，之后稳定成抬一个底栏，很少正常；关→开后下降**半个底栏且一直不恢复**；两种情况**个人主页的视频都正常**，从个人主页返回首页后关→开自行恢复、开→关仍错。

**判读**：
- "第 0 页正常、往后越来越歪、页号大时到半屏" = 行高与表高不同源，每页累计一个底栏差。
- "下降 41.5 = (852-769)/2 且不恢复" = 播放器**画面层在变高的容器里被居中**（上下各让 41.5），不是偏移问题。
- "个人主页正常" = 那边不经过我们的表高/行高接管，也证明修正方向对。

**改动**：
1. 新增 `%hook AWEFeedTableViewController` 接管行高源：`cellHeight`、`heightForRowAtIndexPath:`、`tableView:heightForRowAtIndexPath:`、`smartSlidePageSnapCellHeightForIndex:` 一律返回 `DYYYFeedPageHeight()`（全屏=屏高，非全屏=屏高−底栏）。判据 `DYYYShouldPinFeedRowHeight()`：竖屏 + 已上屏 + 非详情/个人主页。
2. 这样"表高 == 行高"成为构造性事实，`dyyy_invalidateRowHeightsFrom:to:` 的 `页号 × 新表高` 才是对的（上一版按宿主回报行高算，宿主没实现 delegate 就退回表高，等于没改）。
3. `DYYYNormalizePlayerSurfaceInCellView` 改为：`contentView.origin.y = 0`、高度 = 父容器 `bounds.height`（幂等），彻底消掉"在变高容器里居中"导致的 41.5 下沉。详情页/个人主页仍原样放行。

### 追加十一：切换后强制底部容器重排（2026-12-31）

**用户实测（追加十之后）**：开→关仍是**整体抬高一个底栏**，偶尔一两条正常；关→开也变成同样抬一个底栏，但**刷几条后一闪就恢复**。

**判读**：
- 累计式错位消失了（行高/表高同源起作用），41.5 的居中下沉也消失了（画面层钉原点起作用），剩下的只有**恒定 83**。
- 关→开"刷几条后一闪恢复"= 那条 cell 被重建了，重建后立刻正常 → 说明错位是**某一个子容器的残留状态**，不是表/cell 几何。
- 指向 `AWEConcernCellLastView`：它按"已应用偏移"记账（全屏 -83，关闭 +83），但切换开关后抖音**不一定会重新布局它**，于是它还停在 -83，整条视频看起来就抬高一个底栏；偶尔被别的时机重排过的几条正常。

**改动**：新增 `DYYYForceConcernViewRelayout()` / `DYYYForceConcernRelayoutInCell()`（递归找 `AWEConcernCellLastView`，`setNeedsLayout` + `layoutIfNeeded`），在
1. 表高变化后的重建收尾阶段对所有 `visibleCells` 各跑一次；
2. `AWEFeedTableViewCell -didMoveToWindow` 各跑一次（复用回来的 cell 不带着旧偏移上场）。

### 追加十二：关闭态完全交还原生 + 全屏压制非当前页（2026-12-31）

**用户实测（追加十一之后）**：
1. 开→关：前几个抬升到**半屏**，多刷几个后突然恢复正常；
2. 关→开：高度正常了（41.5 与累计错位都没了），但**前两条**的底栏下半部分会闪过下一条视频画面，随后恢复。

**判读**：
- ① 的"半屏"= 我们在**关闭瞬间**去摆画面层，拿到的是宿主中间态（容器还没从 852 收到 769），把中间值钉死了。关闭态本来就该是抖音原生行为，我们不该插手。
- ② 的"底栏下半闪过下一条"= 全屏时当前 cell 只抬到 `zPosition=1`，其余仍是 0，绘制顺序在边界帧上不稳定。

**改动**：
1. `DYYYNormalizePlayerSurfaceInCellView` 增加 `if (!DYYYEnableFullScreen) return;`——**关闭态一行都不碰**；切换收尾时对可见 cell 只做 `setNeedsLayout/layoutIfNeeded`，让抖音自己按原生摆好。
2. 全屏时把非当前页 cell 压到 `zPosition = -1`（当前页 1），边界帧也不会再闪过下一条画面。

### 追加十三：钳住 setCellHeight + 按实际 cell 高度决定是否重建 + 0.3s 网格兜底（2026-12-31）

**用户实测（追加十二之后）**：
1. 开→关：前三四个抬到**半屏**，之后稳定在**高出一个底栏**，少数正常；
2. 关→开：高度正常、但第一个 cell 底栏处闪过下一条；刷几个后出现**回退到前面刷过的视频重新开始**。

**判读**：
- ① 只接管 getter 不够：宿主自己也会 `setCellHeight:` 存一份 ivar，之后**直接读 ivar** 算分页网格。getter 被我们改成 769、ivar 仍是 852 → 表/偏移一套、宿主网格另一套 → 差一个底栏；页号大时累计到半屏。**必须把写入也钳住。**
- ② 的"列表回退"是我们的 `reloadData` 触发的（宿主重建后把自己分页位置往回带）。所以改成**只在可见 cell 的实际高度确实不等于新页高时才重建**，其余情况只修偏移。

**改动**：
1. 新增 `%hook -setCellHeight:`，在接管范围内一律写入 `DYYYFeedPageHeight()`。
2. `dyyy_invalidateRowHeightsFrom:to:` 先遍历 `visibleCells` 比对实际高度，`stale` 才 `reloadData`。
3. 收尾后再加一次 0.30s 的网格兜底：若 `contentOffset` 不是页高的整数倍（宿主自己动过），直接 snap 回去（拖动/减速中放行）。

### 追加十四：三次幂等对账 + 交还宿主重算分页网格（2026-12-31）

**用户实测（追加十三之后）**：
1. 开→关：前几个抬到**屏幕顶部三分之一处**，中间一条回落到"高一个底栏"，之后全部正常；
2. 关→开：前几个同样在**顶部三分之一**，然后刷新一下回正。

**判读**：83×3 / 83×4 ≈ 249 / 332，正是"三分之一屏"。
即：表已经变 769、偏移也按 769 落了页，但**前三四个 cell 仍是按 852 建的老对象**（宿主把 852 的行继续按 852 的位置摆），于是画面按 `83 × 页号` 往上顶，页号 3~4 就顶到三分之一处；滑到新取的行（真实 769）时"突然正常"。这是"逐行收敛"，不是一次性收敛。

**改动**：
1. `dyyy_invalidateRowHeightsFrom:to:` 改为 **`dyyy_reconcileAttempt:oldHeight:newHeight:` 三次幂等对账**（0s / 0.18s / 0.45s），每次检查 `visibleCells` 的实际高度，仍不是新页高就再 `reloadData` 一次；收敛即停，拖动/减速中放行。
2. 每次对账都调用宿主自己的 `applyTableViewLayoutForAllPlatform`——我们只钳"页高"这一个输入，分页网格/内边距/可见 cell 全交给它重算，比我们手算偏移稳。
3. 递归声明放到 hook 外的 `AWEFeedTableView (DYYYReconcile)` 分类里（hook 内声明会与 logos 生成的 `%orig` 符号冲突）。

### 追加十五：底部容器改用 transform 固定位移（2026-12-31）

**用户实测（追加十四之后）**：开→关后"上一个视频留一条底栏在顶部""有的视频下沉一个底栏""再刷又变成抬升一个底栏"，
抬升与正常**来回交替稳定出现**；关→开则是第一个 cell 底栏处灰色填充、之后下沉一个底栏、顶部有上一条的残留，刷下去又突然刷新恢复。

**判读**："抬升/下沉来回交替"= 每个 cell 的位移量各自不同且不稳定。原因是给 `AWEConcernCellLastView` 用的是
"按已应用偏移记账、只补差额"——**宿主每次布局都会把子视图 frame 重算成原始值**，而记账里还写着"已经应用过 83"，
于是这次就不再补，位移被"吃掉"；下一次又补上。谁落到哪个状态取决于该 cell 被布局了几次 → 抬升/下沉交替。
顶部残留一条上一条视频，就是这条 cell 位移少/多了一个底栏后露出的邻格。

**改动**：
1. `AWEConcernCellLastView -layoutSubviews` 不再逐个改子视图 frame，改为设置**自身 `transform`**
   （全屏 `translateY = -底栏`，关闭 `identity`）。transform 叠加在布局之上，宿主怎么重排都不会丢，也不存在记账漂移。
2. `DYYYForceConcernRelayoutInCell()` 同步改成"直接套用 transform"（不再 `layoutIfNeeded`，避免触发整条 cell 重排）。

### 追加十六：首页全屏改为"只补画面层"，彻底不碰表格/cell 几何（2026-12-31）

**为什么换思路**：追加九~十五一路在"表高 ↔ 行高 ↔ 偏移 ↔ 预加载池"这条链上打补丁，每次只换一个症状（半屏 / 半底栏 / 一底栏 / 抬升下沉交替），说明**这条链本身不可控**：宿主的行高、网格、预加载池都是它自己异步维护的，我们在旁边改任何一项都会和它抢。

**新实现（回到用户已经选过的口径）**：
- 表格高度、行高、cell frame、contentOffset **一律不动**（就是抖音原生值）。切换开关不再触发任何重排，也就不存在"老 cell 按旧基准"的问题。
- 全屏只做两件事：
  1. 在 cell 的子树里按**几何**找画面层（满宽 + 顶在 0 + 高度与 cell 差约一条底栏，最大者优先），把它高度补到屏高；
  2. 关掉 cell、cell 首个子视图、所属 `AWEFeedTableView` 的 `clipsToBounds`，让补出来的那一截能盖到底栏区域（原生裁剪会把它剪掉）。
- 关闭时按"上一次在关闭态记录到的原生高度"收回，裁剪恢复原值。原生高度存在关联对象里，不猜 769/852。
- 只在首页主表格生效（`AWEFeedTableView` 且 `origin.y≈0`、满宽），个人主页/详情页天然放行。
- 底栏透明拦截保留（`selectedItemTypeShouldShouldTabBarBackgroundColorFill` / `setTabBarBackgroundColorFill:` 系列 / `AWETabBarSkinContainerView -setHidden:`）。

**已删除**（都是抢宿主布局的）：`AWEFeedTableView -setFrame:` 补高、表高写入、`AWEFeedTableViewController` 行高源接管（getter+setter）、`dyyy_invalidateRowHeightsFrom:to:` / `dyyy_reconcileAttempt` 三次对账、`cancelPreload*` 清池、`AWEConcernCellLastView` 位移（transform 版）。

### 追加十七：画面层补满双路生效 + 开关翻转即刷新（2026-12-31）

**用户实测（追加十六之后）**：开→关**彻底正常**；关→开全屏没生效（底栏仍黑、视频没补），只有底栏透明生效，
而且视频高度完全不再异常。→ 说明"退出切排战场"是对的方向，剩下的只是**执行路径没跑到**。

**没跑到的两个原因**：
1. 补画面层只写在 cell 的 `layoutSubviews`，而切换开关本身**不会触发**任何 cell 重排 → 一次都没执行；
2. 画面层不一定挂在 cell 的直接子视图上，只扫一层找不到。

**改动**：
1. `DYYYFindFeedVideoSurface()` 改成**递归 4 层**按几何找（满宽 + 顶在 0 + 高度与 cell 差不超过 220pt，取最大者），
   并把子视图坐标 `convertRect:toView:` 到 cell 坐标系再判断。
2. 播放器侧双路兜底：`AWEDPlayerFeedPlayerViewController` / `AWEDPlayerViewController_Merge` 的
   `viewDidLayoutSubviews` 里，首页分支直接 `DYYYFillHomeFeedPlayerSurface(self.contentView)`
   （补到屏高、origin.y=0、并沿父链放开 `clipsToBounds`）。
3. 新增 `DYYYInstallHomeFeedFullScreenObserver()`：只在 `DYYYEnableFullScreen` **真的翻转**时，
   0.08s / 0.40s 各刷一次首页可见 cell（`setNeedsLayout` + `layoutIfNeeded`），不重排表格、不动几何。
4. 关闭态仍然按"关闭时记录到的原生高度"收回，裁剪恢复原值。

## 3.0.2-15 正式版：功能清单（只写修好了什么）

> 本节面向使用者与发布说明，只描述**行为**，不写实现细节。实现过程见上面的「追加一 ~ 追加十七」。

### 首页全屏

- **启用首页全屏**：开启后首页视频铺满整屏，底栏区域透明、视频画面延伸到底栏下沿；关闭后立即回到抖音原生布局。
- 开启与关闭之间**来回切换不再产生错位**：不再出现视频抬升/下沉一个底栏、抬到半屏、顶部残留上一条视频、切换瞬间闪帧。
- 该开关只作用于**首页信息流**：个人主页、详情页、搜索结果等页面的布局与原来一致。
- 与「隐藏底栏底色」共用同一套透明处理，同时开启不冲突。

### 首页底栏

- 底栏底色透明后不再被抖音定时刷回实心黑底。
- 底栏图标浮在视频之上，不再遮挡画面内容。

### 评论区

- 评论区「展开 N 条回复」那一行右侧的小黑块已修复，列表复用后仍正常。
- 「评论时间加粗」在两套设置界面里都能找到入口，开启后立即生效。

### 稳定性与适配

- 适配抖音 **41.7.0**：启动不再触发 20 秒看门狗（原来在 `%ctor` 里实化全部类会被系统杀掉）。
- 新增「兼容性自检 → 适配自检报告」，可直接看到哪些 hook 目标、运行时引用类在当前抖音版本里缺失。
- 装饰类改名的界面元素改由运行时改绑，抖音改版后不至于整块功能消失。
- 设置项读取加了一层缓存：改开关立即生效，不再每次读盘，设置页打开与滑动更顺。
- 详情页从个人主页点开作品时"闪一下"的问题已修复。

### 打包

- 包名固定 `DYYY_3.0.2-15_arm64e.deb`，架构 `iphoneos-arm64e`（arm64 + arm64e 合并），已签名，适配 RootHide / ElleKit。

### 正式版收尾：代码盘点与清理（2026-12-31）

- 删除所有"抢宿主布局"的残留声明：`AWEFeedTableView` 上的 `dyyy_raiseCurrentPageCellIfNeeded` / `dyyy_invalidateRowHeightsFrom:to:`
  已随实现一起移除（`AwemeHeaders.h` 同步清理）；`AWEFeedTableViewController` 的分页/行高入口保留声明但注明"仅供查证，不要再用它改布局"。
- `DYYYApplyClip()` 参数改为语义明确的 `restore`（首调记原值，`restore=YES` 时按原值恢复）。
- 首页全屏相关函数加齐注释：`DYYYFindFeedVideoSurface()`（递归 4 层、几何判据）、`DYYYFillFeedSurfaceInCell()`、
  `DYYYFillHomeFeedPlayerSurface()`、`DYYYUnclipChainFrom()`、`DYYYRefreshHomeFeedSurfaces()`、`DYYYInstallHomeFeedFullScreenObserver()`。
- 全量 `make clean && make` 通过，除既有的 `built with an incompatible arm64e ABI compiler`（ld 告警）外无其它告警。

## 3.0.2-15 续：快滑底栏闪烁修复 + RootHide/ElleKit 适配 + 全量盘点（2027-01-02）

### 现象

首页快速上下滑动切换视频时，底栏位置偶尔闪一下（黑色/半透明渐变一闪而过），刷几条后自行恢复。

### 根因（四处，叠加出现）

1. **底部内容容器偏移是累加的**：`AWEConcernCellLastView -layoutSubviews` 里直接写
   `subview.frame.origin.y -= gCurrentTabBarHeight`。每次布局都再减一次 83pt；快速滑动时 cell 反复复用、
   布局反复触发，底部内容一路往上漂，肉眼就是底栏附近跳一下。关掉开关也没人把偏移加回去。
2. **底栏「该不该隐藏背景」的判据会瞬时丢失**：只认 `button.status == 2`（选中态）。快滑/切 tab 的瞬间
   宿主可能重建或动画底栏按钮，这一帧没有任何按钮处于选中态 → `shouldHideBackgrounds` 掉成 NO，
   实心底色被放出来，下一帧又藏回去，就是一次闪烁。
3. **41.7 新增的底栏背景视图没被算作「背景」**：判定只认 `_UIBarBackground` 和「高度≈底栏高的 UIView」，
   而 41.7.0 把底栏背景拆成了独立的 `AWENormalModeTabBarBlurView` / `AWENormalModeTabBarGradientView`。
   这两个视图漏网，宿主一刷就是一条渐变糊在视频上。
4. **画面层查找每次布局都全树遍历**：`DYYYFillFeedSurfaceInCell` 每次 `layoutSubviews` 都递归 4 层 +
   `convertRect:toView:` 重新找画面层。快滑时一帧内好几个 cell 同时布局，这些遍历全压在布局路径上；
   更严重的是画面层一旦被补到屏高（852），就不再满足「比 cell 矮」的判据，**第二次布局起就找不到它**，
   后面宿主把高度/裁剪改回去也得不到纠正。

### 修复

| 位置 | 改法 |
| --- | --- |
| `AWEConcernCellLastView -layoutSubviews` | 不再改子视图 frame，改为对**自身 transform** 记账：全屏恒为 `-底栏高`、关闭恒为 identity。重复布局幂等，关开关自动回位 |
| `DYYYTabBarDecideHideBackgrounds()`（新增） | 选中态判断不出来时**沿用上次的结论**（关联对象缓存），不再掉回 NO |
| `DYYYIsTabBarBackgroundSubview()`（新增） | 把 `AWENormalModeTabBarBlurView` / `AWENormalModeTabBarGradientView` 一并纳入底栏背景集合 |
| `DYYYFillFeedSurfaceInCell()` | 每个 cell 用弱引用**记住认到的画面层**，后续布局直接复用；命中缓存后再校验 `window` 与父子关系 |
| 裁剪恢复 | 原先只恢复 cell，`contentView` 与表格的 `clipsToBounds` 一旦关掉就再没恢复；现在三者都按记录的原值恢复 |
| `AWENormalModeTabBarController` | 补齐 `setShouldTabBarBackgroundColorFill:` / `shouldTabBarBackgroundColorFill`（41.7 有直接读写属性的路径，绕过了原拦截） |
| `AWETabBarSkinContainerView` | 补 `didMoveToWindow`：换肤重建出的新皮肤容器挂到窗口时补一次隐藏 |

### RootHide / ElleKit 1.2-3 适配核对

- **hook 引擎**：工程用 Logos `internal` 生成器，运行时只走 `class_copyMethodList` + `method_setImplementation`，
  产物 `llvm-nm -u` 里没有任何 `MSHookMessageEx` / Orion / CydiaSubstrate 符号 → 不依赖 Substrate，ElleKit 可直接加载。
  已把 `#import <substrate.h>` 从 `DYYY.xm` 移除（此前只是空头文件依赖）。
- **依赖声明**：`control` 与 `tools/build_deb.sh` 的 `Depends` 由 `mobilesubstrate` 改为 `mobilesubstrate | ellekit`
  （ElleKit 的 packaging/control 里 `Provides: mobilesubstrate (= 99)`，两种写法都能解析，显式写 `| ellekit` 更直白）。
- **注入过滤**：`DYYY.plist` 仅按 Bundles 过滤 `com.ss.iphone.ugc.Aweme` / `com.ss.iphone.ugc.aweme.lite`，
  无 Executables、无路径硬编码，RootHide 下不需要 `@JBROOT@` 替换。
- **路径**：全源码 `grep /var/jb|/var/tmp|/tmp/|/Library/|/usr/lib` 零命中；文件读写全部走
  `NSDocumentDirectory` / `NSTemporaryDirectory()`（沙盒内），RootHide 隐根路径下天然可用。
- **产物**：`iphoneos-arm64e`（arm64 + arm64e 合并）、`ldid -S` 已签名、包内布局
  `Library/MobileSubstrate/DynamicLibraries/{DYYY.dylib,DYYY.plist}`。

### 全量源码盘点（26 个 .xm/.m，28,295 行 + 26 个头文件 3,131 行）

- `%hook` 目标共 277 个，其中 **40 个不在 41.7.0 的 AwemeCore 类表里**。逐个核对后：
  - **11 个是 UIKit/系统类**（`UIView`、`UILabel`、`UIButton`、`UIViewController`、`UIWindow`、`UICollectionView`、
    `UIImageView`、`UITextField`、`UITextView`、`UIMenu`、`MTKView`）——本来就不在 AwemeCore 里，正常。
  - **11 个是本仓库的别名 hook**（`DYYYLPxxx` × 7、`DYYYCommentInteractionBaseLabel`、`DYYYCommentBaseFooterView`），
    通过 `%init(Group, 别名 = 运行时解析到的类)` 绑定，不是死 hook。
  - **真正缺失的是 14 个**（41.7.0 已删除/改名），与 `docs/41.7.0-diff.json` 一致：
    `AFDSkylightCellBubble`、`AWEAwesomeSplashFeedCellOldAccessoryView`、`AWECommentPanelHeaderSwiftImpl_CommentHeaderGeneralView`、
    `AWECommentPanelHeaderSwiftImpl_CommentHeaderGoodsView`、`AWECommentPanelHeaderSwiftImpl_CommentHeaderTemplateAnchorView`、
    `AWECommentPanelListSwiftImpl_CommentBottomTipsContainerViewController`、`AWECommentSwiftBizUI_CommentInteractionBaseLabel`、
    `AWEFeedPauseRelatedWordComponent`、`AWEIncentiveSwiftImplDOUYINLite_IncentivePendantContainerView`、`AWELuckyCatBannerView`、
    `AWEPOILivePurchaseAtmosphereView`、`AWEPlayInteractionDescriptionScrollView`、`AWEPlayInteractionElementMaskView`、
    `AWEPlayInteractionStrongifyShareContentView`。
    其中 `AWEFeedPauseRelatedWordComponent` / `AWELuckyCatBannerView` / `AWEAwesomeSplashFeedCellOldAccessoryView` /
    `AWEPlayInteractionElementMaskView` 已由 `DYYYInstallAdaptiveHiders()` 的候选表在运行时改绑；
    `BDMultiContentContainer_ImageContentView`、`CommentInputContainerView`、`IESLiveDynamicRankListEntranceView` 在 41.7.0 里
    是 Swift 点号类名（`BDMultiContentContainer.ImageContentView` 等），运行时按点号名可取到。
- `%new` 34 个、`%ctor` 6 个、设置键 308 个；`TODO/FIXME` 仅 1 处（`#pragma mark - 详情页几何诊断（3.0.2-7 临时）`，诊断探针，默认关闭）。
- 源码里没有写死的越狱路径、没有 Substrate C API、没有 fishhook/dlopen 符号注入。

### 构建

`REV=15 THEOS=~/theos bash tools/build_deb.sh` → `packages/DYYY_3.0.2-15_arm64e.deb`（580,484 B，版本号按约定不递增）。

## 3.0.2-15 续：自检报告页跟随抖音主题（2027-01-02）

**问题**：`DYYYCompatReportViewController` 全部用 iOS 系统动态色（`systemGroupedBackgroundColor` / `labelColor` / `secondaryLabelColor`）。抖音用自家 `AWEUIThemeManager` 管主题，不走系统 trait，所以抖音切到深色时该页仍是系统浅色的白底黑字，与 App 其它页面割裂。

**改法**：
- 取色来源统一到项目既有的 `[DYYYUtils isDarkMode]`（内部读 `AWEUIThemeManager` 的 `isLightTheme`），与「关于」「筛选」面板同一套抖音配色：深色底 `#161823` / 卡片 `#1F2022` / 主文 `#F2F2F4`；浅色底 `#F2F2F4` / 卡片白 / 主文 `#161823`；次文为主文 55% 透明度；强调色抖音粉 `#FE2C55`。
- 导航栏用 `UINavigationBarAppearance` 不透明底 + 主题标题色 + 清除阴影线，`barStyle` 随主题切换。
- 分组标题/脚注改为自定义 `UILabel` 并返回 `UITableViewAutomaticDimension`（系统默认高度会截断长脚注）。
- cell 每次出列重设三色（section 3 会把主文降为次文色，复用时不能沿用）。
- 抖音切主题不触发 `traitCollectionDidChange`，所以在 `viewWillAppear` 按当前主题重着色。

**顺手清掉的冗余**：`summaryLabel` 原先只被赋值、从未加入视图层级（不可见的死代码）。改为表格头视图，并把检测摘要真正显示出来，高度用 `systemLayoutSizeFitting` 自适应。

