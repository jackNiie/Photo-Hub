#!/bin/bash
# 把 Photo Hub 打包成可以双击运行的 .app，并顺手做一个 DMG。
# 用法：在 Finder 里双击本文件；或在终端 `./打包成 App.command`。
set -e
cd "$(dirname "$0")"

APP_NAME="Photo Hub"
BUILD_DIR="build"
DIST_DIR="dist"
APP="$DIST_DIR/$APP_NAME.app"
DMG="$DIST_DIR/$APP_NAME.dmg"

mkdir -p "$BUILD_DIR"

echo "==> 编译 Release（通用二进制：Intel + Apple Silicon）"
xcodebuild -project ImageViewer.xcodeproj \
           -scheme ImageViewer \
           -configuration Release \
           -derivedDataPath "$BUILD_DIR/DerivedData" \
           build > "$BUILD_DIR/build.log" 2>&1 || { tail -30 "$BUILD_DIR/build.log"; echo "编译失败，日志：$BUILD_DIR/build.log"; exit 1; }

BUILT="$BUILD_DIR/DerivedData/Build/Products/Release/$APP_NAME.app"
[ -d "$BUILT" ] || { echo "没找到产物：$BUILT"; exit 1; }

echo "==> 组装到 $APP"
mkdir -p "$DIST_DIR"
rm -rf "$APP"
ditto "$BUILT" "$APP"

echo "==> 本机签名（ad-hoc，够本机/自己几台 Mac 用）"
codesign --force --deep --sign - "$APP" >/dev/null
codesign --verify --deep --strict "$APP" && echo "签名校验通过"

echo "==> 打包 DMG"
rm -f "$DMG"
hdiutil create -volname "$APP_NAME" -srcfolder "$APP" -ov -format UDZO "$DMG" >/dev/null

echo
echo "完成："
echo "  应用：$(pwd)/$APP"
echo "  安装包：$(pwd)/$DMG"
echo "把它们拖进「应用程序」文件夹即可。"
open "$DIST_DIR"
