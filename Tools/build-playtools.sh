#!/bin/zsh
# 로그인 버그를 고친 PlayTools를 소스에서 빌드해서 쿨다운이 쓸 수 있게 둔다. (Xcode 필요)
#
# FirebaseAuth는 로그인 정보를 목록으로 달라고 하는데 PlayTools는 하나만 돌려줘서, 게임을 켤 때마다 로그아웃된다.
# 아직 정식 반영되지 않은 수정안을 PlayCover 4.0.0-prerelease에 든 PlayTools와 같은 소스에 더한다.
#   https://github.com/PlayCover/PlayTools/pull/240
#
# 설치는 쿨다운이 게임이 꺼져 있을 때 한다. 이 스크립트는 설치된 PlayTools를 건드리지 않는다.
set -euo pipefail

BASE=e222ce0        # v4.0.0-prerelease
FIX=0dc2366e47e1db1b8393f354c0d3bffd137696ad # PR 240 (검토한 커밋으로 고정)
KNOWN_SHA1=50920133b33765353296804e4a4ce5e92d257ed1 # 4.0.0-prerelease에 든 PlayTools
BUNDLED=/Applications/PlayCover.app/Contents/Frameworks/PlayTools.framework
WORK="$HOME/Library/Caches/Cooldown-PlayTools"
STORE="$HOME/Library/Application Support/Cooldown/PlayTools"

if [[ "$(shasum "$BUNDLED/Versions/A/PlayTools" | cut -d' ' -f1)" != "$KNOWN_SHA1" ]]; then
    echo "이 PlayCover에 든 PlayTools는 확인한 버전(4.0.0-prerelease)이 아니라서 멈춰요."
    echo "새 버전에 이미 수정이 들어갔는지 PR 240을 확인해 주세요."
    exit 1
fi

rm -rf "$WORK"
mkdir -p "$WORK"
git clone -q https://github.com/PlayCover/PlayTools "$WORK/src"
cd "$WORK/src"
git fetch -q origin "$FIX"
git checkout -q "$BASE"
git diff "$(git merge-base origin/master "$FIX")" "$FIX" -- PlayTools/MysticRunes/PlayedApple.swift | git apply

echo "빌드 중 (1~2분)…"
# FASTLANE=1이면 SwiftLint 단계를 건너뛴다.
if ! FASTLANE=1 xcodebuild -project PlayTools.xcodeproj -scheme PlayTools -configuration Release \
    -destination 'generic/platform=iOS' -derivedDataPath "$WORK/build" CODE_SIGNING_ALLOWED=NO build > "$WORK/build.log" 2>&1; then
    echo "빌드 실패: $WORK/build.log"
    exit 1
fi

# 원본에서 실행 파일만 바꾼다. PlayCover의 빌드 과정처럼 iOS용을 Mac Catalyst용으로 표시한다.
NEW="$WORK/PlayTools.framework"
ditto "$BUNDLED" "$NEW"
vtool -set-build-version maccatalyst 11.0 14.0 -replace -output "$NEW/Versions/A/PlayTools" \
    "$WORK/build/Build/Products/Release-iphoneos/PlayTools.framework/PlayTools" 2>/dev/null
chmod 755 "$NEW/Versions/A/PlayTools"
codesign --force --sign - "$NEW"
codesign --verify --deep --strict "$NEW"

sha() { shasum -a 256 "$1/Versions/A/PlayTools" | cut -d' ' -f1 }
rm -rf "$STORE"
mkdir -p "$STORE"
ditto "$NEW" "$STORE/PlayTools.framework"
printf '{"original":"%s","patched":"%s"}\n' "$(sha "$BUNDLED")" "$(sha "$NEW")" > "$STORE/manifest.json"
rm -rf "$WORK"
echo "완료: $STORE"
echo "PlayCover를 한 번 열면 원본이 깔리고, 게임이 꺼져 있을 때 쿨다운이 수정본으로 바꿔요."
