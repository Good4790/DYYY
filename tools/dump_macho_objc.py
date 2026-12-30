#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
离线解析 Mach-O 的 ObjC 类/方法清单（不需要越狱设备、不需要 class-dump、不联网）。

用途：拿不到目标 App 时，把「解密后的主二进制」丢给本脚本，导出类名 + 各自方法。
      加 --only 后只保留 DYYY 依赖的那批类，产物通常在几十~几百 KB，方便上传。

用法：
    python3 dump_macho_objc.py <二进制路径> [-o 输出.json] [--only deps-manifest.json]

注意：
    - 必须是「已解密」的二进制（砸壳包里的 Payload/xxx.app/xxx）；加密包只能拿到乱码。
    - fat（universal）包会逐 slice 解析，结果合并。
    - Swift 类会同时给出 mangled 名（_TtC…）与去前缀的点分名（Module.Class），便于和 objc_getClass 对齐。
"""
import json
import struct
import sys
import argparse


# arm64e / dyld chained fixups：指针带 PAC 与 next/bind 位，真实目标在低位。
# 不同链式格式的目标位宽不同（36 / 43 / 47 位）且可能是相对镜像基址的偏移，
# 这里按「候选掩码 + 能否映射到文件」来逐个试，命中即用。
CANDIDATE_MASKS = (0xFFFFFFFFF, 0x7FFFFFFFFFF, 0x7FFFFFFFFFFF, 0xFFFFFFFFFFFFFFFF)


def _raw_u64(binary, off):
    return struct.unpack_from("<Q", binary.data, off)[0]


class Bin:
    def __init__(self, data, base=0, name="slice"):
        self.data = data
        self.base = base          # slice 在整文件中的起点
        self.name = name
        self.segments = []        # (vmaddr, vmsize, fileoff, filesize)
        self.sections = {}        # sectname -> (addr, size, offset)
        self.image_base = 0

    def u32(self, off):
        return struct.unpack_from("<I", self.data, off)[0]

    def u64(self, off):
        return struct.unpack_from("<Q", self.data, off)[0]

    def s32(self, off):
        return struct.unpack_from("<i", self.data, off)[0]

    def va2off(self, va):
        for vmaddr, vmsize, fileoff, filesize in self.segments:
            if vmaddr <= va < vmaddr + vmsize and (va - vmaddr) < filesize:
                return fileoff + (va - vmaddr)
        return None

    def resolve_va(self, raw):
        """把可能是 PAC/chained 编码的指针还原成可映射的 VA"""
        for mask in CANDIDATE_MASKS:
            cand = raw & mask
            if cand == 0:
                continue
            if self.va2off(cand) is not None:
                return cand
            if self.va2off(cand + self.image_base) is not None:
                return cand + self.image_base
        return None

    def cstr(self, va):
        off = self.va2off(va)
        if off is None or off >= len(self.data):
            return None
        end = self.data.find(b"\x00", off)
        if end < 0:
            return None
        try:
            return self.data[off:end].decode("utf-8", "replace")
        except Exception:
            return None


def parse_macho(bin_obj, header_off=0):
    d = bin_obj.data
    magic = struct.unpack_from("<I", d, header_off)[0]
    if magic != 0xFEEDFACF:
        return False
    ncmds = struct.unpack_from("<I", d, header_off + 16)[0]
    off = header_off + 32
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", d, off)
        if cmd == 0x19:  # LC_SEGMENT_64
            segname = d[off + 8:off + 24].split(b"\x00")[0].decode("ascii", "replace")
            vmaddr, vmsize, fileoff, filesize = struct.unpack_from("<QQQQ", d, off + 24)
            bin_obj.segments.append((vmaddr, vmsize, fileoff, filesize))
            if fileoff == 0 and bin_obj.image_base == 0:
                bin_obj.image_base = vmaddr
            nsects = struct.unpack_from("<I", d, off + 64)[0]
            s = off + 72
            for _ in range(nsects):
                sectname = d[s:s + 16].split(b"\x00")[0].decode("ascii", "replace")
                addr, size = struct.unpack_from("<QQ", d, s + 32)
                file_off = struct.unpack_from("<I", d, s + 48)[0]
                bin_obj.sections[sectname] = (addr, size, file_off)
                s += 80
        off += cmdsize
    return True


def demangle_swift(name):
    """_TtC33AWECommentLongPressPanelSwiftImpl37CommentLongPressPanelSaveImageElement
       -> AWECommentLongPressPanelSwiftImpl.CommentLongPressPanelSaveImageElement"""
    if not name or not name.startswith("_Tt"):
        return None
    rest = name[3:]
    if rest[:1] in ("C", "V", "O"):
        rest = rest[1:]
    parts, i = [], 0
    while i < len(rest):
        j = i
        while j < len(rest) and rest[j].isdigit():
            j += 1
        if j == i:
            return None
        ln = int(rest[i:j])
        seg = rest[j:j + ln]
        if len(seg) != ln:
            return None
        parts.append(seg)
        i = j + ln
    if len(parts) < 2:
        return "." .join(parts) if parts else None
    return ".".join(parts)


def read_methods(b, method_list_va):
    off = b.va2off(method_list_va)
    if off is None:
        return []
    entsize_flags = b.u32(off)
    count = b.u32(off + 4)
    if count == 0 or count > 20000:
        return []
    relative = bool(entsize_flags & 0x80000000)
    out = []
    if relative:
        # 相对方法列表：nameOffset 是相对「该字段自身地址」的偏移
        p = off + 8
        addr = method_list_va + 8
        for _ in range(count):
            name_off = b.s32(p)
            name = b.cstr(addr + name_off)
            if name:
                out.append(name)
            p += 12
            addr += 12
    else:
        p = off + 8
        for _ in range(count):
            sel_ptr = b.resolve_va(b.u64(p))
            name = None
            if 0 < sel_ptr < (1 << 48):
                name = b.cstr(sel_ptr)
                if name is None:
                    # selref 里存的是指向字符串的指针
                    inner = b.va2off(sel_ptr)
                    if inner is not None and inner + 8 <= len(b.data):
                        inner_ptr = b.resolve_va(b.u64(inner))
                        name = b.cstr(inner_ptr) if inner_ptr else None
            if name:
                out.append(name)
            p += 24
    return out


def dump_selectors(b):
    """__objc_methname 里是所有出现过的选择子名，用来判断某方法是否还在"""
    out = set()
    if "__objc_methname" not in b.sections:
        return out
    addr, size, _ = b.sections["__objc_methname"]
    off = b.va2off(addr)
    if off is None:
        return out
    blob = b.data[off:off + size]
    for chunk in blob.split(b"\x00"):
        if chunk:
            try:
                out.add(chunk.decode("utf-8", "replace"))
            except Exception:
                pass
    return out


def dump(b, limit_only=None):
    classes = {}
    if "__objc_classlist" not in b.sections:
        return classes
    addr, size, _ = b.sections["__objc_classlist"]
    n = size // 8
    for i in range(n):
        entry_off = b.va2off(addr + i * 8)
        if entry_off is None:
            continue
        cls_va = b.resolve_va(b.u64(entry_off))
        if cls_va is None:
            continue
        data_off = b.va2off(cls_va + 32)
        if data_off is None:
            continue
        bits = b.u64(data_off)
        ro_va = bits & 0x00007FFFFFFFFFF8
        if b.va2off(ro_va) is None:
            ro_va = b.resolve_va(bits & ~0x7) or 0
        if not ro_va or b.va2off(ro_va) is None:
            continue
        name_va_off = b.va2off(ro_va + 24)
        if name_va_off is None:
            continue
        name_ptr = b.resolve_va(b.u64(name_va_off))
        name = b.cstr(name_ptr) if name_ptr else None
        if not name:
            continue
        methods_va_off = b.va2off(ro_va + 32)
        methods = []
        if methods_va_off is not None:
            mlist = b.resolve_va(b.u64(methods_va_off))
            if mlist:
                methods = read_methods(b, mlist)
        key = name
        alt = demangle_swift(name)
        classes[key] = {"methods": methods, "swiftName": alt}
        if alt and alt != name:
            classes.setdefault(alt, {"methods": methods, "swiftName": alt, "mangled": name})
    if limit_only:
        wanted = set(limit_only)
        classes = {k: v for k, v in classes.items() if k in wanted or (v.get("mangled") in wanted)}
    return classes


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("binary")
    ap.add_argument("-o", "--output", default="objc-dump.json")
    ap.add_argument("--only", help="只保留该清单里的类（deps-manifest.json）")
    a = ap.parse_args()
    a.only_selectors = []

    data = open(a.binary, "rb").read()
    wanted = None
    if a.only:
        man = json.load(open(a.only, encoding="utf-8"))
        s = set(man.get("hook_classes", {}))
        s |= set(man.get("runtime_class_names", []))
        s |= set(man.get("header_declared_classes", []))
        wanted = s
        a.only_selectors = man.get("hook_selectors", [])

    slices = []
    magic_be = struct.unpack_from(">I", data, 0)[0]
    if magic_be in (0xCAFEBABE, 0xCAFEBABF):
        n = struct.unpack_from(">I", data, 4)[0]
        p = 8
        for _ in range(n):
            cputype, cpusub, off, size, align = struct.unpack_from(">IIIII", data, p)
            slices.append((cputype, data[off:off + size], off))
            p += 20
    else:
        slices.append((0, data, 0))

    all_classes = {}
    all_selectors = set()
    for cputype, blob, fileoff in slices:
        b = Bin(blob)
        b.sections = {}
        if not parse_macho(b):
            continue
        all_selectors |= dump_selectors(b)
        got = dump(b, wanted)
        for k, v in got.items():
            if k not in all_classes or len(v["methods"]) > len(all_classes[k]["methods"]):
                all_classes[k] = v

    if wanted:
        wanted_sel = set(a.only_selectors or [])
        payload = {
            "binary": a.binary,
            "classCountInBinary": len(all_classes),
            "classes": all_classes,
            "missingClasses": sorted(c for c in wanted if c not in all_classes),
            "selectorFound": sorted(s for s in wanted_sel if s in all_selectors),
            "selectorMissing": sorted(s for s in wanted_sel if s not in all_selectors),
        }
        print("依赖类命中 %d / %d，缺失 %d" % (len(wanted) - len(payload["missingClasses"]), len(wanted), len(payload["missingClasses"])))
        if wanted_sel:
            print("依赖方法命中 %d / %d，缺失 %d" % (len(payload["selectorFound"]), len(wanted_sel), len(payload["selectorMissing"])))
        for m in payload["missingClasses"][:20]:
            print("  缺失类:", m)
        for m in payload["selectorMissing"][:20]:
            print("  缺失方法:", m)
    else:
        payload = {"binary": a.binary, "classCount": len(all_classes),
                   "classes": all_classes, "selectors": sorted(all_selectors)}
        print("类数量：%d，选择子 %d" % (len(all_classes), len(all_selectors)))

    json.dump(payload, open(a.output, "w", encoding="utf-8"), ensure_ascii=False)
    print("-> %s" % a.output)


if __name__ == "__main__":
    main()
