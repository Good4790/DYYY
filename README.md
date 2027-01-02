# DYYY3

基于 Theos / Logos 的抖音 UI 调整 Tweak，适配 **抖音 41.2.0**，当前版本 `3.0`。

> 仅供学习交流，禁止用于任何商业用途，请在下载后 24 小时内自行删除。

- 支持方案：rootless / roothide
- 系统要求：iOS 14.0+
- 进入设置：抖音内 **双指长按**，或在 **抖音「设置」页** 找到 DYYY 入口

## 本版（3.0.2-15）修好了什么

- **首页全屏**：开启后视频铺满整屏、底栏透明；关闭即回原生。开关来回切换不再出现视频抬升/下沉、抬到半屏、顶部残留上一条视频、闪帧。
- **首页底栏**：底色透明后不会被抖音刷回实心黑底，图标浮于画面之上。
- **快速滑动不再闪底栏**：连续快速上下切换视频时，底栏位置不再出现黑色/渐变一闪而过；底部文案区也不会越刷越往上漂。
- **评论区**：「展开 N 条回复」右侧小黑块修复（含列表复用）。
- **评论时间加粗**：两套设置界面均有入口，开启立即生效。
- **稳定性**：适配抖音 41.7.0，启动不再触发 20 秒看门狗；新增「兼容性自检」，改版后能直接看到缺了哪些 hook 目标。
- **详情页**：从个人主页点开作品"闪一下"已修复。
- **兼容性自检页**：底色、字色跟随抖音深浅主题，与 App 其它页面一致。

> 只在**首页信息流**生效的功能不会影响个人主页、详情页、搜索结果等页面。

## 说明

41.x 之后抖音大量界面迁移到 Swift 模块，并改用新的播放架构，旧版本的不少功能因此失效。本版针对 41.2.0 重新适配，并将部分 UI 逻辑下沉到数据层，以提升稳定性与抗改版能力。

## 目录

- [构建与打包](#构建与打包)
- [远程配置](#远程配置)
- [解析下载接口](#解析下载接口)
- [许可证](#许可证)

## 41.7.0 适配版（3.0.2-2）

抖音 41.7.0 把一批装饰视图类删了/改名了（实测 AwemeCore 1.01 GB、135,314 个类）。这一版没去猜类名硬改 `%hook`，
而是加了 `DYYYViewHider`：启动时按候选表挑「是 UIView 子类且自己实现 layoutSubviews」的类挂上去，
绑定结果在「兼容性自检」报告第四段可见。

实测统计：hook 类 275 个命中 261，13 个类在 41.7.0 已不存在；hook 方法 498 个里只有 7 个真缺失。
详细清单见 `docs/41.7.0-适配分析.md`、diff 数据见 `docs/41.7.0-diff.json`。

### 启动看门狗的坑（3.0.2-3 已修）

`objc_getClassList` 会触发 `realizeAllClasses()`，把全进程类一次性 `+initialize`。在 `%ctor`（dyld 初始化栈内）
调用它，实测在 iPhone 14 Pro / iOS 16.1.2 + 抖音 41.7.0 上直接把启动拖过 20 秒看门狗（0x8BADF00D，culprit 指向 DYYY.dylib）。
现在类名索引改用 `objc_copyClassNamesForImage`（只读名字不实化），取类时才 `objc_getClass`；自适应挂载延后 1 秒走后台队列。

## 加固版（3.0.2-1）

在 3.0.2 基础上加了一层「兼容性自检」，不改任何既有功能的默认行为：

- 启动时后台扫一遍全部 275 个 hook 目标 + 67 个运行时引用类，缺哪些直接写进抖音设置页
  **DYYY → 兼容性自检 → 适配自检报告**，支持复制全文、重新检测。
- `objc_getClass` 全部改为带别名兜底的 `DYYYClassC`：类改名（模块前缀变化）时按同名类自动改指，
  并在报告第三段列出"请求名 → 实际类"。
- 全局 `UIView` 的 `setFrame:` / `setBackgroundColor:` / `layoutSubviews` 加了开关短路，
  两个相关开关全关时不再遍历响应链。

适配新版抖音的路线：`tools/extract_deps.py` 出清单 → 拿到目标版本类清单后用
`tools/diff_for_version.py --headers <dump目录>` 出「缺失类 / 方法改名」两张表 → 逐项改别名或重写 hook。
详见 `docs/CHANGELOG.md`。

## 构建与打包

需先配置 [Theos](https://github.com/roothide/theos)（roothide 分支）及对应 iOS SDK。

```bash
# roothide 方案打包
make package SCHEME=roothide FINALPACKAGE=1

# rootless 方案
make package SCHEME=rootless FINALPACKAGE=1

# 安装到设备（需配置 THEOS_DEVICE_IP）
make package INSTALL=1

# CI / 无人值守
GITHUB_ACTIONS=true make package
```

产物输出到 `packages/`。建议用 `Makefile.local` 覆盖 `THEOS_DEVICE_IP` 等本地配置，不要直接改主 `Makefile`。

## 远程配置

可通过远程 JSON 批量下发设置，默认地址见 `DYYYConstants.h` 的 `DYYY_REMOTE_CONFIG_URL`：

```json
{
  "mode": "DYYY_MODE_PATCH",
  "data": {
    "ExampleKey": true
  }
}
```

`mode` 可选 `DYYY_MODE_PATCH`（补丁，默认）或 `DYYY_MODE_REPLACE`（覆盖）。

## 解析下载接口

自定义下载接口返回 JSON 时，按以下字段解析视频、图片、音频与封面。

```json
{
  "code": 200,
  "msg": "success",
  "data": {
    "video_list": [
      { "url": "https://video.com/hd.mp4", "level": "高清" },
      { "url": "https://video.com/sd.mp4", "level": "标清" }
    ],
    "video_url": "https://video.com/main.mp4",
    "cover": "https://image.com/cover.jpg",
    "music": "https://audio.com/bgm.mp3",
    "images": [
      "https://image.com/photo1.jpg",
      "https://image.com/photo2.jpg"
    ]
  }
}
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `video_list` | 对象数组 | 多清晰度选项，含 `url` 与 `level` |
| `videos` | 字符串数组 | 多个视频 URL |
| `video_url` | 字符串 | 单个视频 URL（优先） |
| `video` | 字符串 | 单个视频 URL（备用） |
| `url` | 字符串 | 通用资源 URL（视频优先） |
| `cover` | 字符串 | 封面图 URL（主） |
| `pics` | 字符串 | 封面图 URL（备用） |
| `music` | 字符串 | 背景音乐 URL（主） |
| `music_url` | 字符串 | 背景音乐 URL（备用） |
| `images` | 字符串数组 | 附加图片集合 |
| `img` | 字符串数组 | 附加图片集合（备用） |

## 踩过的坑：主页点开作品"闪一下"（3.0.2-4）

全屏模式下从个人主页点开作品，详情页首帧会先按 `父视图高度 - 底栏高度`（956→873）渲染一帧，
第二次 layout 才被拉满到 956。这一跳发生在 push 转场结束之后，画面已静止，所以肉眼就是"闪一下"。

修法不是把纠正写得更狠，而是**让它第一帧就发生**：
首个 layout 时 `contentView.superview.frame` 常常还是 873，光用它算必然算错；
改成 `MAX(父视图高度, self.view.bounds.size.height)` 取最终高度，纠正就落在转场动画里，看不见。
所有 frame 赋值再包一层 `CATransaction setDisableActions:YES`，避免隐式动画插值。

同一类错误的另一种形态：主页作品图 y 偏移写 `origin.y += 底栏高度`，
而 `layoutSubviews` 每次都进，等于每帧叠一份高度 —— 必须改成"记基准 y → 目标 = 基准 + 底栏"的绝对定位。

## 许可证

详见 [`LICENSE`](LICENSE)。
