#!/bin/zsh
# 쿨다운을 빌드해서 ~/Applications/Cooldown.app 으로 설치한다.
#
#   ./build.sh         빌드 + 설치
#   ./build.sh run     빌드 + 설치 + 실행
#   ./build.sh --zip   빌드 + 설치 + 배포용 zip 생성 (GitHub Release 업로드용)
#   ./build.sh test    자체 테스트 (Sources/Core)
#
# Apple Silicon과 Intel 맥 모두에서 실행되는 Universal 앱으로 만든다.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${VERSION:-0.2.0}"
BUILD_DIR="$HOME/Library/Caches/Cooldown-build"
APP="$HOME/Applications/Cooldown.app"

mkdir -p "$BUILD_DIR"

# iCloud가 동기화하며 소스 파일을 건드리면 swiftc가 "modified during the build"로 멈추므로,
# 소스를 iCloud 밖으로 복사해서 컴파일한다.
SRC="$BUILD_DIR/src"
rm -rf "$SRC"
mkdir -p "$SRC/Core" "$SRC/App" "$SRC/Tests" "$SRC/Lighthouse"
cp Sources/Core/*.swift "$SRC/Core/"
cp Sources/App/*.swift "$SRC/App/"
cp Tests/*.swift "$SRC/Tests/"
cp Vendor/LighthouseSDK/*.swift "$SRC/Lighthouse/" # 등대 SDK (Tools/update-lighthouse.sh 로 복사한 것)

if [[ "${1:-}" == "test" ]]; then
    swiftc -swift-version 5 "$SRC"/Core/*.swift "$SRC"/Tests/main.swift -o "$BUILD_DIR/selftest"
    exec "$BUILD_DIR/selftest"
fi

for ARCH in arm64 x86_64; do
    echo "빌드 중: $ARCH"
    swiftc -O -swift-version 5 -target "$ARCH-apple-macosx14.0" \
        -framework AppKit -framework ServiceManagement -framework UserNotifications \
        "$SRC"/Core/*.swift "$SRC"/App/*.swift "$SRC"/Lighthouse/*.swift -o "$BUILD_DIR/Cooldown-$ARCH"
done
lipo -create "$BUILD_DIR/Cooldown-arm64" "$BUILD_DIR/Cooldown-x86_64" -output "$BUILD_DIR/Cooldown"

pkill -x Cooldown 2>/dev/null || true
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD_DIR/Cooldown" "$APP/Contents/MacOS/Cooldown"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.sonbumsu.cooldown</string>
    <key>CFBundleName</key><string>Cooldown</string>
    <key>CFBundleDisplayName</key><string>쿨다운</string>
    <key>CFBundleExecutable</key><string>Cooldown</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHumanReadableCopyright</key><string>© 2026 sonbumsu. MIT License.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "설치 완료: $APP"

if [[ "${1:-}" == "--zip" ]]; then
    ZIP="$BUILD_DIR/Cooldown-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP" # .app 번들 구조와 서명을 유지한 채 압축
    echo "배포용 zip: $ZIP"
fi

if [[ "${1:-}" == "run" ]]; then
    open "$APP"
else
    echo "실행: open \"$APP\""
fi
