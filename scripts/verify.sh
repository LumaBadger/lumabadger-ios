#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
xcodebuild -version
ruby scripts/contract_audit.rb
bash scripts/test_release_version.sh
(
  cd Packages/LumaBadgerKit
  # Keep GUI Git clients' environment out of SwiftPM's manifest subprocesses.
  env -i HOME="$HOME" TMPDIR="${TMPDIR:-/tmp}" USER="$(id -un)" \
    PATH=/usr/bin:/bin:/usr/sbin:/sbin LC_ALL=en_US.UTF-8 \
    DEVELOPER_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}" \
    /usr/bin/swift test --disable-automatic-resolution
)
xcodebuild build -project LumaBadger.xcodeproj -scheme LumaBadger \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "${LUMABADGER_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/LumaBadgerVerification}" \
  -onlyUsePackageVersionsFromResolvedFile CODE_SIGNING_ALLOWED=NO
