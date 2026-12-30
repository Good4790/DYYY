#!/usr/bin/env python3
# 从 DYYY 源码抽取全部对外依赖（hook 类/方法、运行时类名、AwemeHeaders 声明），
# 用于与目标抖音版本（如 41.7.0）的 class-dump 结果做 diff，快速定位失效项。
import re, json, sys, glob, os

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
hooks = {}          # class -> set(method sig)
cur = None
for f in sorted(glob.glob(os.path.join(root, "*.xm"))):
    for line in open(f, encoding="utf-8", errors="ignore"):
        s = line.strip()
        m = re.match(r"^%hook\s+([A-Za-z0-9_$]+)", s)
        if m:
            cur = m.group(1); hooks.setdefault(cur, set()); continue
        if s.startswith("%end"):
            cur = None; continue
        if cur and re.match(r"^[-+]\s*\(", s):
            sig = re.sub(r"\s*\{$", "", s)
            hooks[cur].add(sig)

runtime = set()
for f in glob.glob(os.path.join(root, "*.xm")) + glob.glob(os.path.join(root, "*.m")):
    txt = open(f, encoding="utf-8", errors="ignore").read()
    runtime |= set(re.findall(r'NSClassFromString\(@"([^"]+)"\)', txt))
    runtime |= set(re.findall(r'objc_getClass\("([^"]+)"\)', txt))
    runtime |= set(re.findall(r'%c\(([A-Za-z0-9_$]+)\)', txt))

headers = set()
hp = os.path.join(root, "AwemeHeaders.h")
if os.path.exists(hp):
    headers = set(re.findall(r"@interface\s+([A-Za-z0-9_$]+)\s*[:(]", open(hp, encoding="utf-8", errors="ignore").read()))

def sel_of(sig):
    body = sig.split(")", 1)[1] if ")" in sig else sig
    parts = re.findall(r"([A-Za-z_][A-Za-z0-9_]*)\s*:", body)
    if parts:
        return "".join(p + ":" for p in parts)
    m = re.search(r"([A-Za-z_][A-Za-z0-9_]*)", body)
    return m.group(1) if m else None


hook_selectors = sorted({s for sigs in hooks.values() for s in (sel_of(x) for x in sigs) if s})

manifest = {
    "hook_classes": {k: sorted(v) for k, v in sorted(hooks.items())},
    "runtime_class_names": sorted(runtime),
    "header_declared_classes": sorted(headers),
    "hook_selectors": hook_selectors,
}
out = os.path.join(root, "deps-manifest.json")
json.dump(manifest, open(out, "w", encoding="utf-8"), ensure_ascii=False, indent=1)

n_methods = sum(len(v) for v in hooks.values())
print(f"hook 类 {len(hooks)} 个 / hook 方法 {n_methods} 个")
print(f"hook 选择子 {len(hook_selectors)} 个")
print(f"运行时类名 {len(runtime)} 个 / AwemeHeaders 声明 {len(headers)} 个")
print(f"合计待核对类名 {len(set(hooks) | runtime | headers)} 个 -> {out}")
