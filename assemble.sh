#!/bin/bash
# 手工组装 rootless deb：Theos 只负责编译，这里精确控制每个文件的位置。
set -u

ROOT="$(pwd)"
STAGE="$ROOT/final_stage"
JB="$STAGE/var/jb"
DLIB_DIR="$JB/Library/MobileSubstrate/DynamicLibraries"
BUNDLE_DIR="$JB/Library/PreferenceBundles"
LOADER_DIR="$JB/Library/PreferenceLoader/Preferences"

rm -rf "$STAGE"
mkdir -p "$DLIB_DIR" "$BUNDLE_DIR" "$LOADER_DIR" "$STAGE/DEBIAN"

# 1) 主 tweak
DYLIB="$ROOT/.theos/obj/debug/CCLiveRender.dylib"
if [ ! -f "$DYLIB" ]; then echo "::error::missing dylib: $DYLIB"; exit 1; fi
# 关键校验：rootless dylib 必须有 LC_RPATH，否则 dyld 找不到 CydiaSubstrate，
# tweak 会被 SpringBoard 静默跳过（设置面板却照常显示，极易误判为 hook 写法问题）。
RPATHS=$(otool -l "$DYLIB" 2>/dev/null | awk '/LC_RPATH/{f=1} f&&/path /{print $2; f=0}')
echo "dylib rpath: $RPATHS"
if ! echo "$RPATHS" | grep -q "/var/jb/usr/lib"; then
  echo "::error::dylib missing LC_RPATH /var/jb/usr/lib — tweak will not inject into SpringBoard"
  exit 1
fi
# 关键校验：A14/arm64e 设备的 SpringBoard 是 arm64e 二进制，只注入 arm64e slice。
# 纯 arm64 的 dylib 会被 dyld 静默拒载，%ctor 不执行、hook 全失效。
# 必须确认 fat dylib 同时含 arm64 和 arm64e 两个 slice。
echo "=== dylib 架构 ==="
lipo -info "$DYLIB" 2>&1 | while IFS= read -r line; do echo "::notice::[ARCH] $line"; done
if ! lipo -info "$DYLIB" 2>/dev/null | grep -q "arm64e"; then
  echo "::error::dylib missing arm64e slice — will NOT inject into A14 SpringBoard. Check ARCHS = arm64 arm64e and Xcode ld64."
  exit 1
fi
cp "$DYLIB" "$DLIB_DIR/" || exit 1
cp "$ROOT/CCLiveRender.plist" "$DLIB_DIR/" || exit 1

# 2) 设置面板 bundle
BUNDLE="$ROOT/.theos/obj/debug/CCLiveRenderPrefs.bundle"
if [ ! -d "$BUNDLE" ]; then echo "::error::missing bundle: $BUNDLE"; exit 1; fi
# 关键校验：A14 设备的「设置」进程是 arm64e 二进制，纯 arm64 的 bundle 会被
# dyld 拒载，设置页报「未能载入软件包，因为它已损坏或丢失必要的资源」。
# 必须确认 bundle 可执行文件同时含 arm64 和 arm64e 两个 slice。
BUNDLE_SRC_EXEC="$BUNDLE/CCLiveRenderPrefs"
if [ ! -f "$BUNDLE_SRC_EXEC" ]; then echo "::error::missing bundle executable: $BUNDLE_SRC_EXEC"; exit 1; fi
echo "=== bundle 架构 ==="
lipo -info "$BUNDLE_SRC_EXEC" 2>&1 | while IFS= read -r line; do echo "::notice::[BUNDLE_ARCH] $line"; done
if ! lipo -info "$BUNDLE_SRC_EXEC" 2>/dev/null | grep -q "arm64e"; then
  echo "::error::bundle missing arm64e slice — 设置页会报已损坏或丢失必要的资源。Check prefs/Makefile ARCHS = arm64 arm64e."
  exit 1
fi
cp -R "$BUNDLE" "$BUNDLE_DIR/" || exit 1

# 3) PreferenceLoader 入口 + 图标
cp "$ROOT/layout/Library/PreferenceLoader/Preferences/CCLiveRender.plist" "$LOADER_DIR/" || exit 1
cp "$ROOT/layout/Library/PreferenceLoader/Preferences/CCLiveRender.png" "$LOADER_DIR/" || exit 1

# 4) control — ensure a trailing blank line (dpkg-deb requires it)
# 不生成 postinst：强制 killall SpringBoard 会让 Sileo 一装完就自动注销，
# 注销时机应交还用户，由 Sileo 完成页让用户自择「立即注销 / 稍后注销」。
cp "$ROOT/control" "$STAGE/DEBIAN/control" || exit 1
printf '\n' >> "$STAGE/DEBIAN/control"

# 5) 权限 —— 先统一 644，再把需要可执行的文件改回 755
chmod -R 755 "$STAGE/var"
find "$STAGE" -type f -exec chmod 644 {} \;
chmod 755 "$DLIB_DIR/CCLiveRender.dylib"
BUNDLE_EXEC="$BUNDLE_DIR/CCLiveRenderPrefs.bundle/CCLiveRenderPrefs"
if [ -f "$BUNDLE_EXEC" ]; then chmod 755 "$BUNDLE_EXEC"; fi

# 6) 打包（macos-15-intel 无 dpkg-deb，用纯 python 的 pack_deb.py）
DEB_OUT="$ROOT/CCLiveRender.deb"
echo "=== control 内容 ==="
cat "$STAGE/DEBIAN/control"
python3 "$ROOT/pack_deb.py" "$STAGE" "$DEB_OUT" || exit 1
[ -s "$DEB_OUT" ] || { echo "::error::empty deb"; exit 1; }

echo "=== bundle 完整内容 ==="
ls -la "$BUNDLE_DIR/CCLiveRenderPrefs.bundle/" | while IFS= read -r line; do echo "::notice::[BUNDLE] $line"; done
echo "=== 关键文件校验 ==="
python3 - "$DEB_OUT" <<'PYEOF'
import sys, tarfile, io, struct
path = sys.argv[1]
raw = open(path, "rb").read()
assert raw[:8] == b"!<arch>\n", "not ar"
pos = 8
members = {}
while pos < len(raw):
    hdr = raw[pos:pos+60]; pos += 60
    name = hdr[:16].decode().strip().rstrip("/")
    size = int(hdr[48:58].decode().strip())
    members[name] = raw[pos:pos+size]
    pos += size + (size & 1)
data = members.get("data.tar.gz")
assert data, "no data.tar.gz"
names = set()
with tarfile.open(fileobj=io.BytesIO(data), mode="r:*") as tf:
    for m in tf.getmembers():
        names.add(m.name.lstrip("./"))
keys = [
  "var/jb/Library/MobileSubstrate/DynamicLibraries/CCLiveRender.dylib",
  "var/jb/Library/PreferenceBundles/CCLiveRenderPrefs.bundle/CCLiveRenderPrefs",
  "var/jb/Library/PreferenceBundles/CCLiveRenderPrefs.bundle/Info.plist",
  "var/jb/Library/PreferenceBundles/CCLiveRenderPrefs.bundle/Root.plist",
  "var/jb/Library/PreferenceLoader/Preferences/CCLiveRender.plist",
  "var/jb/Library/PreferenceLoader/Preferences/CCLiveRender.png",
]
ok = True
for k in keys:
    hit = any(n == k or n.endswith("/"+k) for n in names)
    print(("::notice::[OK] " if hit else "::error::[MISSING] ") + k)
    if not hit: ok = False
if not ok: sys.exit(1)
PYEOF
echo "DEB_SIZE=$(wc -c < "$DEB_OUT")"
