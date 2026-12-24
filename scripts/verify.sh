#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -version
ruby scripts/contract_audit.rb
bash scripts/test_release_version.sh
(cd Packages/LumaBadgerKit && swift test --disable-automatic-resolution)
xcodebuild build -project LumaBadger.xcodeproj -scheme LumaBadger \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "${LUMABADGER_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/LumaBadgerVerification}" \
  -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO
