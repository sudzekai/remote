#!/bin/bash
set -euo pipefail
version=$2
[[ $version =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]]
[[ $1 == remote-web-"$version"-* && ${1##*-} =~ ^[a-f0-9]{32}$ ]]
stage="$HOME/remote-web-$version-${1##*-}"
cd "$stage"
test "$(pwd -P)" = "$stage"
echo "$3  SHA256SUMS" | sha256sum -c -
sha256sum --quiet -c SHA256SUMS
api=http://127.0.0.1:8784/api/updates/v1
curl -fsS "$api/latest" | cmp - latest.json
curl -fsS "$api/windows-x64/$version" | cmp - Remote-Windows-x64.zip
curl -fsS "$api/linux-arm64/$version" | cmp - Remote-Linux-arm64.tar.gz
echo "Both published packages verified"
for file in latest.json Remote-Windows-x64.zip Remote-Linux-arm64.tar.gz remote-web CHANGELOG.md remote-web.service remote-web.conf install-web.sh VERSION SHA256SUMS; do
    unlink "$stage/$file"
done
cd "$HOME"
rmdir "$stage"
echo "Temporary release files removed"
