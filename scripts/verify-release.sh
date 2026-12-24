#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
identity=$(bash scripts/release_version.sh "${1:?expected release tag}" "${2:?expected release workflow run number}")
VERSION=$(sed -n 's/^version=//p' <<< "$identity")
BUILD=$(sed -n 's/^build=//p' <<< "$identity")
scripts/verify.sh
derived="${LUMABADGER_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/LumaBadgerVerification}"
xcodebuild build -project LumaBadger.xcodeproj -scheme LumaBadger \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$derived" -onlyUsePackageVersionsFromResolvedFile \
  CODE_SIGNING_ALLOWED=NO MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD"
app="$derived/Build/Products/Release-iphoneos/LumaBadger.app"
test "$(plutil -extract CFBundleShortVersionString raw "$app/Info.plist")" = "$VERSION"
test "$(plutil -extract CFBundleVersion raw "$app/Info.plist")" = "$BUILD"
test "$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")" = org.lumabadger.player
test "$(plutil -extract CFBundleDisplayName raw "$app/Info.plist")" = LumaBadger
test "$(plutil -extract NSBonjourServices.0 raw "$app/Info.plist")" = _lumabadger._tcp
plutil -lint "$app/PrivacyInfo.xcprivacy"
cmp THIRD_PARTY_NOTICES.md "$app/THIRD_PARTY_NOTICES.md"
echo "Verified unsigned $VERSION ($BUILD) at $(git rev-parse HEAD)"
