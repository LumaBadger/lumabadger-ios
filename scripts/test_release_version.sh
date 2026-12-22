#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
for pair in 'v1.2.3 stable' 'v1.2.3-rc.1 candidate' 'v1.2.3-beta.12 internal'; do
  result=$(bash release_version.sh "${pair% *}" 42)
  test "$result" = "$(printf 'version=1.2.3\nbuild=1042\nchannel=%s' "${pair#* }")"
done
for tag in 'v1.2' '1.0.0' 'v1.2.3-rc' 'v1.0.0-rc1' 'v1.2.3-rc.0' 'v01.0.0' 'v1.2.3+local'; do
  if bash release_version.sh "$tag" 1 2>/dev/null; then exit 1; fi
done
if bash release_version.sh v1.2.3 0 2>/dev/null; then exit 1; fi
