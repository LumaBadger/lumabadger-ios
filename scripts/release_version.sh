#!/usr/bin/env bash
# Emit only validated values for GITHUB_OUTPUT. A rerun keeps its build number.
set -euo pipefail
tag=${1:?expected a release tag}
run=${2:?expected a workflow run number}
number='(0|[1-9][0-9]*)'
if ! [[ "$tag" =~ ^v$number\.$number\.$number(-(beta|rc)\.[1-9][0-9]*)?$ && "$run" =~ ^[1-9][0-9]*$ ]]; then
  echo 'Expected vX.Y.Z, vX.Y.Z-beta.N or vX.Y.Z-rc.N and a positive run number' >&2
  exit 1
fi
version=${tag#v}
case "$tag" in
  *-beta.*) channel=internal ;;
  *-rc.*) channel=candidate ;;
  *) channel=stable ;;
esac
printf 'version=%s\nbuild=%d\nchannel=%s\n' "${version%%-*}" "$((run + 1000))" "$channel"
