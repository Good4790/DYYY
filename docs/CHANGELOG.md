# CHANGELOG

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
