/*
 * DYYY 适配用：在抖音进程内导出「所有已加载 ObjC 类 + 各自方法」到 JSON
 *
 * 用法（设备已越狱、已开 SSH、已装 frida-server）：
 *   1) 先正常打开抖音，等它加载到首页
 *   2) frida -U -n Aweme -l tools/frida_dump_classes.js --no-pause
 *   3) 产物：设备上 /var/mobile/Documents/dyyy-classes.json
 *      取回：scp root@<设备IP>:/var/mobile/Documents/dyyy-classes.json .
 *
 * 说明：
 * - 只枚举 ObjC 运行时里的类；抖音里以 NSObject 子类形式暴露给 ObjC 的 Swift 类
 *   （如 AWECommentPanelListSwiftImpl.CommentBaseFooterView）同样能枚举到，
 *   而这正是 DYYY 用 objc_getClass("模块名.类名") 取的那批。
 * - 纯 Swift（非 @objc）类型不在这里，那部分只能从二进制符号表里看，交给工具侧处理。
 */
(function () {
  if (!ObjC.available) {
    console.log("[DYYY] 当前进程没有 ObjC 运行时，脚本退出");
    return;
  }

  var OUTPUT_PATH = "/var/mobile/Documents/dyyy-classes.json";
  var bundleId = "unknown";
  try {
    bundleId = ObjC.classes.NSBundle.mainBundle().bundleIdentifier().toString();
  } catch (e) {}

  var grouped = ObjC.enumerateLoadedClassesSync(); // { imagePath: [className, ...] }
  var allNames = [];
  for (var image in grouped) {
    var list = grouped[image];
    for (var i = 0; i < list.length; i++) {
      allNames.push(list[i]);
    }
  }
  console.log("[DYYY] 已加载类 " + allNames.length + " 个，开始抓方法…（可能需要 30~90 秒）");

  var result = {};
  var done = 0;
  for (var n = 0; n < allNames.length; n++) {
    var name = allNames[n];
    var cls = ObjC.classes[name];
    if (!cls) continue;

    var entry = { methods: [], superclass: null };
    try {
      var sup = cls.$superClass;
      if (sup && sup.$className) entry.superclass = sup.$className;
    } catch (e) {}

    try {
      var own = cls.$ownMethods; // ["- -[Xxx foo]", "+ +[Xxx bar]"]
      for (var m = 0; m < own.length; m++) {
        var raw = own[m];
        // 去掉类名前缀，只保留 "实例方法 foo:bar:" 这种便于比对的形态
        var cut = raw.indexOf("] ");
        entry.methods.push(cut >= 0 ? raw.slice(0, 3) + raw.slice(cut + 2) : raw);
      }
    } catch (e) {}

    result[name] = entry;

    done++;
    if (done % 5000 === 0) {
      console.log("[DYYY] 进度 " + done + " / " + allNames.length);
    }
  }

  var payload = {
    dumpedAt: new Date().toISOString(),
    bundleId: bundleId,
    classCount: Object.keys(result).length,
    classes: result
  };

  var f = new File(OUTPUT_PATH, "w");
  f.write(JSON.stringify(payload));
  f.flush();
  f.close();

  console.log("[DYYY] 完成：" + payload.classCount + " 个类 -> " + OUTPUT_PATH);
})();
