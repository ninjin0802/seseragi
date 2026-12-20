#!/bin/sh
# build/Seseragi.app を作る。使い方：./build.sh && open build/Seseragi.app
set -eu
cd "$(dirname "$0")"
swift build -c release
app=build/Seseragi.app/Contents
rm -rf build/Seseragi.app
mkdir -p $app/MacOS $app/Resources
cp "$(swift build -c release --show-bin-path)/Komado" $app/MacOS/
cp App/Info.plist $app/
# 版の番号は App/Info.plist だけに書く。かっこの中の番号は、コミットの数
plutil -replace CFBundleVersion -string "$(git rev-list --count HEAD 2>/dev/null || echo 1)" $app/Info.plist
cp -R Web Icons $app/Resources/
[ build/Komado.icns -nt Scripts/icon.png ] || { swift Scripts/icon.swift build/Komado.iconset && iconutil -c icns build/Komado.iconset -o build/Komado.icns; }
cp build/Komado.icns $app/Resources/
codesign --force --options runtime --sign - --entitlements App/Komado.entitlements build/Seseragi.app
