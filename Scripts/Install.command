#!/bin/bash
set -euo pipefail

script_directory="$(cd "$(dirname "$0")" && pwd)"
workflow_name="Compare Plan Revisions.workflow"
if [[ -d "$script_directory/Plan Revision Compare EN.app" ]]; then
    app_src="${1:-$script_directory/Plan Revision Compare EN.app}"
    workflow_src="${2:-$script_directory/$workflow_name}"
else
    app_src="${1:-$script_directory/../dist/Plan Revision Compare EN.app}"
    workflow_src="${2:-$script_directory/../Packaging/$workflow_name}"
fi
apps="$HOME/Applications"
services="$HOME/Library/Services"
app="$apps/Plan Revision Compare EN.app"
workflow="$services/$workflow_name"

if [[ ! -d "$app_src" || ! -d "$workflow_src" ]]; then
    echo "The app or Finder Quick Action is missing. Build from source with Scripts/build.sh or extract the full preview ZIP." >&2
    exit 1
fi
/usr/bin/codesign --verify --deep --strict "$app_src"
/usr/bin/plutil -lint "$workflow_src/Contents/Info.plist" "$workflow_src/Contents/document.wflow" >/dev/null
app_identifier() {
    /usr/bin/plutil -extract CFBundleIdentifier raw "$1/Contents/Info.plist" 2>/dev/null
}
is_english_workflow() {
    /usr/bin/plutil -extract actions.0.action.ActionParameters.COMMAND_STRING raw \
        "$1/Contents/document.wflow" 2>/dev/null | /usr/bin/grep -Fq 'Plan Revision Compare EN.app/Contents/Helpers/PlanWorker'
}
if [[ "$(app_identifier "$app_src" || true)" != "com.planrevisioncompare.en.settings" ]] ||
    ! is_english_workflow "$workflow_src"; then
    echo "The app and Quick Action must both be from the English preview." >&2
    exit 1
fi
mkdir -p "$apps" "$services"

if [[ -L "$app" || -L "$workflow" ]]; then
    echo "Installation stopped because a destination is a symbolic link." >&2
    exit 1
fi
if [[ -e "$app" ]] && [[ "$(app_identifier "$app" || true)" != "com.planrevisioncompare.en.settings" ]]; then
    echo "Another app with this filename already exists in your Applications folder." >&2
    exit 1
fi
if [[ -e "$workflow" ]] && ! is_english_workflow "$workflow"; then
    echo "Another Quick Action with this filename already exists in your Services folder." >&2
    exit 1
fi

app_stage="$(/usr/bin/mktemp -d "$apps/.planrevision-en-install.XXXXXX")"
workflow_stage="$(/usr/bin/mktemp -d "$services/.planrevision-en-install.XXXXXX")"
installed_app=0
installed_workflow=0
complete=0
cleanup() {
    if [[ "$complete" == 0 ]]; then
        if [[ "$installed_app" == 1 ]]; then mv "$app" "$app_stage/failed.app"; fi
        if [[ "$installed_workflow" == 1 ]]; then mv "$workflow" "$workflow_stage/failed.workflow"; fi
        if [[ -e "$app_stage/previous.app" ]]; then mv "$app_stage/previous.app" "$app"; fi
        if [[ -e "$workflow_stage/previous.workflow" ]]; then mv "$workflow_stage/previous.workflow" "$workflow"; fi
    fi
    rm -rf "$app_stage" "$workflow_stage"
}
trap cleanup EXIT

/usr/bin/ditto "$app_src" "$app_stage/new.app"
/usr/bin/ditto "$workflow_src" "$workflow_stage/new.workflow"
if [[ -e "$app" ]]; then mv "$app" "$app_stage/previous.app"; fi
if [[ -e "$workflow" ]]; then mv "$workflow" "$workflow_stage/previous.workflow"; fi
mv "$app_stage/new.app" "$app"
installed_app=1
mv "$workflow_stage/new.workflow" "$workflow"
installed_workflow=1
complete=1
/System/Library/CoreServices/pbs -update || true
printf '%s\n' "Installed in $app" "Finder Quick Action: Compare Plan Revisions"
