#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(uname -m)" != arm64 ]]; then
    echo "Build the Apple Silicon preview on an arm64 Mac." >&2
    exit 1
fi

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.build/module-cache}"
./Scripts/build.sh release
app="Plan Revision Compare EN.app"
workflow="Compare Plan Revisions.workflow"
version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw "dist/$app/Contents/Info.plist")"
archive="Plan-Revision-Compare-$version-Preview-macOS-Apple-Silicon-EN.zip"
stage="$(/usr/bin/mktemp -d "$PWD/.build/macos-package.XXXXXX")"
trap 'rm -rf "$stage"; rm -f "$stage.zip"' EXIT

/usr/bin/ditto "dist/$app" "$stage/$app"
/usr/bin/ditto "Packaging/$workflow" "$stage/$workflow"
/usr/bin/install -m 755 Scripts/Install.command "$stage/Install.command"
cp "Packaging/Start Here.txt" LICENSE "$stage/"
mkdir "$stage/docs"
cp docs/installation.md "$stage/docs/"
swift Scripts/smoke-fixtures.swift "$stage/Examples"

/usr/bin/codesign --verify --deep --strict "$stage/$app"
/usr/bin/plutil -lint "$stage/$workflow/Contents/Info.plist" "$stage/$workflow/Contents/document.wflow"
/usr/bin/ditto -c -k --norsrc "$stage" "$stage.zip"
mv -f "$stage.zip" "dist/$archive"
(
    cd dist
    /usr/bin/shasum -a 256 "$archive" > SHA256SUMS-macOS.txt
)
printf '%s\n' "Created dist/$archive"
