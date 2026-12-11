#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-release}"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.build/module-cache}"
mkdir -p "$CLANG_MODULE_CACHE_PATH"
swift_flags=(-c "$mode")
if [[ "${PLAN_COMPARE_DISABLE_SWIFTPM_SANDBOX:-0}" == 1 ]]; then
    swift_flags+=(--disable-sandbox --build-system native)
fi
swift build "${swift_flags[@]}" >&2
bin_dir="$(swift build "${swift_flags[@]}" --show-bin-path)"
app="dist/Plan Revision Compare EN.app"
mkdir -p "$app/Contents/"{MacOS,Helpers}
install -m 755 "$bin_dir/PlanSettings" "$app/Contents/MacOS/PlanSettings"
install -m 755 "$bin_dir/PlanWorker" "$app/Contents/Helpers/PlanWorker"
install -m 644 Packaging/App-Info.plist "$app/Contents/Info.plist"
if [[ "$mode" == release ]]; then
    /usr/bin/strip -S "$app/Contents/MacOS/PlanSettings"
    /usr/bin/strip -S "$app/Contents/Helpers/PlanWorker"
fi
python3 Scripts/stage-pdfium.py "$app/Contents"
codesign --force --sign - "$app/Contents/Frameworks/libpdfium.dylib"
codesign --force --sign - "$app/Contents/Helpers/PlanWorker"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
