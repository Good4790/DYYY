#!/usr/bin/env python3
# 由 deps-manifest.json 生成 DYYYCompatManifest.h（编译进 tweak 的自检清单）
import json, os
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
m = json.load(open(os.path.join(root, "deps-manifest.json"), encoding="utf-8"))
hooks = m["hook_classes"]; runtime = m["runtime_class_names"]
hook_only = [(k, len(v)) for k, v in sorted(hooks.items(), key=lambda kv: (-len(kv[1]), kv[0]))]
rt_only = [r for r in runtime if r not in hooks]

lines = []
lines.append("// 自动生成，请勿手改；来源 tools/extract_deps.py 产出的 deps-manifest.json")
lines.append("#ifndef DYYYCompatManifest_h")
lines.append("#define DYYYCompatManifest_h")
lines.append("")
lines.append("typedef struct { const char *name; int hookCount; } DYYYCompatEntry;")
lines.append("")
lines.append(f"static const DYYYCompatEntry kDYYYHookClassEntries[] = {{")
for n, c in hook_only:
    lines.append(f'    {{"{n}", {c}}},')
lines.append("};")
lines.append(f"static const int kDYYYHookClassCount = {len(hook_only)};")
lines.append("")
lines.append("static const char * const kDYYYRuntimeClassNames[] = {")
for n in rt_only:
    lines.append(f'    "{n}",')
lines.append("};")
lines.append(f"static const int kDYYYRuntimeClassCount = {len(rt_only)};")
lines.append("")
lines.append("#endif")
open(os.path.join(root, "DYYYCompatManifest.h"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
print(f"hook 类 {len(hook_only)} 个，仅运行时引用 {len(rt_only)} 个")
