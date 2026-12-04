#!/bin/zsh
# 歇会儿 RestCat — macOS 构建
#   ./build.sh          本机架构，产出 build/歇会儿.app
#   ./build.sh --release  通用二进制（Apple 芯片 + Intel），打包免安装 build/RestCat-macOS-Universal.zip
set -e
cd "$(dirname "$0")"
VERSION="${VERSION:-0.1.0}"
APP="build/歇会儿.app"
SRC=(src/main.swift src/cat.swift src/settings.swift)
FW=(-framework Cocoa -framework SwiftUI -framework CoreAudio -framework CoreMediaIO -framework ServiceManagement)

rm -rf build && mkdir -p build
if [[ "$1" == "--release" ]]; then
  swiftc -O -swift-version 5 -target arm64-apple-macos14.2 "${SRC[@]}" -o build/RestCat-arm64 "${FW[@]}"
  swiftc -O -swift-version 5 -target x86_64-apple-macos14.2 "${SRC[@]}" -o build/RestCat-x86_64 "${FW[@]}"
  lipo -create build/RestCat-arm64 build/RestCat-x86_64 -output build/RestCat
  rm build/RestCat-arm64 build/RestCat-x86_64
else
  swiftc -O -swift-version 5 "${SRC[@]}" -o build/RestCat "${FW[@]}"
fi

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mv build/RestCat "$APP/Contents/MacOS/"
cp ../assets/AppIcon.icns "$APP/Contents/Resources/" 2>/dev/null || true
cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>歇会儿</string>
  <key>CFBundleDisplayName</key><string>歇会儿</string>
  <key>CFBundleIdentifier</key><string>io.github.jooollyzhao.restcat</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleExecutable</key><string>RestCat</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSMinimumSystemVersion</key><string>14.2</string>
</dict></plist>
EOF
codesign --force --deep -s - "$APP"
echo "OK → $PWD/$APP"

if [[ "$1" == "--release" ]]; then
  (cd build && ditto -c -k --sequesterRsrc --keepParent "歇会儿.app" RestCat-macOS-Universal.zip)
  echo "OK → $PWD/build/RestCat-macOS-Universal.zip"
fi
