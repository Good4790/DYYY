#!/usr/bin/env bash
# 在 Linux 云主机上构建 DYYY 的 iphoneos-arm64e deb（无 macOS / 无 theos roothide scheme 时用）
# 依赖：~/theos（含 iPhoneOS16.5.sdk 与 linux 交叉工具链）、ldid、dpkg-deb
set -euo pipefail
cd "$(dirname "$0")/.."

export THEOS="${THEOS:-$HOME/theos}"
VERSION=$(awk -F': ' '/^Version:/{print $2}' control)
REV="${REV:-1}"
OUT="packages/com.huami.dyyy_${VERSION}-${REV}_iphoneos-arm64e.deb"
BIN="$THEOS/toolchain/linux/iphone/bin"

echo "==> 编译（arm64 + arm64e）"
make clean >/dev/null 2>&1 || true
make

echo "==> 合并 universal"
mkdir -p build/DYYYdeb/Library/MobileSubstrate/DynamicLibraries build/DYYYdeb/DEBIAN
"$BIN/llvm-lipo" -create .theos/obj/arm64/DYYY.dylib .theos/obj/arm64e/DYYY.dylib \
    -output build/DYYYdeb/Library/MobileSubstrate/DynamicLibraries/DYYY.dylib

echo "==> 签名"
"$BIN/ldid" -S build/DYYYdeb/Library/MobileSubstrate/DynamicLibraries/DYYY.dylib
cp DYYY.plist build/DYYYdeb/Library/MobileSubstrate/DynamicLibraries/

echo "==> 写 control"
SIZE=$(du -k build/DYYYdeb/Library/MobileSubstrate/DynamicLibraries/DYYY.dylib | cut -f1)
cat > build/DYYYdeb/DEBIAN/control <<EOF
Package: com.huami.dyyy
Name: DYYY
Version: ${VERSION}-${REV}
Description: ${DESCRIPTION:-加固版：启动自检 hook 目标缺失情况并写入设置页报告，全局 UIView hook 增加短路，类解析增加别名兜底。}
 仅供学习交流，请在 24 小时内自觉删除。
Homepage: https://github.com/Good4790/DYYY
Section: Tweaks
Depends: firmware (>= 5.0), mobilesubstrate | ellekit
Priority: optional
Maintainer: huami
Author: huami
Icon: https://Mieing.Github.io/repo/file/TikTok.png
Architecture: iphoneos-arm64e
Installed-Size: ${SIZE}
EOF

echo "==> 打包 $OUT"
mkdir -p packages
dpkg-deb --root-owner-group -Zxz --build build/DYYYdeb "$OUT"
dpkg-deb -I "$OUT" | sed -n '1,20p'
ls -lh "$OUT"
