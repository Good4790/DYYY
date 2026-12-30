#!/usr/bin/env python3
# 用目标抖音版本的类清单与 deps-manifest.json 做 diff，输出适配清单。
# 用法：
#   python3 tools/diff_for_version.py --headers ~/dump41.7.0      # class-dump -H 产出的头文件目录
#   python3 tools/diff_for_version.py --classlist classes.txt      # 一行一个类名（od/大小写无关）
import re, json, sys, os, glob, argparse

ap = argparse.ArgumentParser()
ap.add_argument("--headers", help="class-dump -H 输出的 .h 目录")
ap.add_argument("--classlist", help="纯类名清单 txt")
ap.add_argument("--manifest", default="deps-manifest.json")
a = ap.parse_args()

man = json.load(open(a.manifest, encoding="utf-8"))
known, methods = set(), {}   # class -> set(selector 前缀)

if a.headers:
    for f in glob.glob(os.path.join(a.headers, "*.h")):
        txt = open(f, encoding="utf-8", errors="ignore").read()
        for cls, body in re.findall(r"@interface\s+([A-Za-z0-9_$]+)\s*[:{]([^@]*)", txt, re.S):
            known.add(cls)
            ms = set()
            for line in body.splitlines():
                line = line.strip()
                if line.startswith(("-", "+")) and "(" in line:
                    nm = re.findall(r"\)\s*([A-Za-z0-9_:]+)", line)
                    if nm:
                        ms.add(nm[0].split(":")[0])
            methods.setdefault(cls, set()).update(ms)
elif a.classlist:
    for line in open(a.classlist, encoding="utf-8", errors="ignore"):
        line = line.strip()
        if line:
            known.add(line.split(".")[-1])
else:
    sys.exit("需要 --headers 或 --classlist")

wanted = set(man["hook_classes"]) | set(man["runtime_class_names"]) | set(man["header_declared_classes"])
missing = sorted(c for c in wanted if c not in known and c.split(".")[-1] not in known)
present = sorted(wanted - set(missing))

print(f"目标版本已存在类 {len(present)} / 缺失 {len(missing)} （共核对 {len(wanted)}）\n")
print("## 缺失类（必须改别名或放弃该功能）")
for c in missing:
    n = len(man["hook_classes"].get(c, []))
    print(f"- {c}  (hook 方法 {n})" if n else f"- {c}")

if methods:
    print("\n## 类存在但 hook 方法可能改名")
    for c, sigs in man["hook_classes"].items():
        if c in missing or c not in methods:
            continue
        avail = methods[c]
        lost = [s for s in sigs if re.search(r"\)\s*([A-Za-z0-9_]+)", s) and re.search(r"\)\s*([A-Za-z0-9_]+)", s).group(1) not in avail]
        if lost:
            print(f"- {c}: {', '.join(lost)}")
