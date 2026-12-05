#!/bin/zsh
# 編譯影音盒（Intel＋Apple 晶片通用，macOS 12 以上），輸出 影音盒.app 和 影音盒.zip
set -e
D=${0:A:h}; cd $D
A=$D/影音盒.app
rm -rf $A build; mkdir -p $A/Contents/MacOS $A/Contents/Resources build
swiftc -O -target x86_64-apple-macos12 -o build/x86 main.swift
swiftc -O -target arm64-apple-macos12 -o build/arm main.swift
lipo -create build/x86 build/arm -output $A/Contents/MacOS/影音盒
mkdir -p $A/Contents/Resources/icons && { [ -d icons ] && cp icons/* $A/Contents/Resources/icons/ || true; }
swift icon.swift build 360 && cp build/touch.png $A/Contents/Resources/ && swift icon.swift build/AppIcon.iconset >/dev/null && iconutil -c icns build/AppIcon.iconset -o $A/Contents/Resources/AppIcon.icns
cat > $A/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>影音盒</string><key>CFBundleDisplayName</key><string>影音盒</string>
<key>CFBundleIdentifier</key><string>local.tvbox.app</string><key>CFBundleExecutable</key><string>影音盒</string>
<key>CFBundleIconFile</key><string>AppIcon</string><key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string><key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>12.0</string><key>NSHighResolutionCapable</key><true/>
<key>CFBundleDevelopmentRegion</key><string>zh_TW</string>
</dict></plist>
P
codesign --force --deep -s - $A
rm -rf build
cd $D && ditto -c -k --keepParent 影音盒.app 影音盒.zip
echo 好了：$D/影音盒.zip
