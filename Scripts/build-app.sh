#!/bin/zsh
set -euo pipefail

script_dir=${0:A:h}
project_dir=${script_dir:h}
configuration=${CONFIGURATION:-debug}
app_dir="$project_dir/build/Switcher.app"
scratch_dir="$project_dir/.build-app/$configuration"
contents_dir="$app_dir/Contents"
macos_dir="$contents_dir/MacOS"
helpers_dir="$contents_dir/Helpers"
resources_dir="$contents_dir/Resources"

cd "$project_dir"
swift build -c "$configuration" --scratch-path "$scratch_dir"
binary_dir=$(swift build -c "$configuration" --scratch-path "$scratch_dir" --show-bin-path)

if [[ "$app_dir" != "$project_dir/build/Switcher.app" ]]; then
    print -u2 "Refusing to replace unexpected app path: $app_dir"
    exit 1
fi

rm -rf "$app_dir"
mkdir -p "$macos_dir"
mkdir -p "$helpers_dir"
mkdir -p "$resources_dir"
cp "$binary_dir/Switcher" "$macos_dir/Switcher"
cp "$binary_dir/SwitcherWatchdog" "$helpers_dir/SwitcherWatchdog"
cp "$project_dir/Resources/Info.plist" "$contents_dir/Info.plist"
cp "$project_dir/Resources/AppIcon.icns" "$resources_dir/AppIcon.icns"

sign_identity=${SIGN_IDENTITY:-}
if [[ -z "$sign_identity" ]]; then
    # Developer ID first: macOS ties its permissions to the team, so they survive a renewed
    # certificate, and an Apple Development certificate added later by Xcode changes nothing.
    for kind in "Developer ID Application" "Apple Development"; do
        sign_identity=$(security find-identity -v -p codesigning | sed -n "s/.*\"\(${kind}:[^\"]*\)\".*/\1/p" | head -n 1)
        if [[ -n "$sign_identity" ]]; then break; fi
    done
fi
sign_identity=${sign_identity:--}
sign_args=(--force --sign "$sign_identity")
# Debug builds skip Apple's timestamp server, so they also work offline.
if [[ "$configuration" == "debug" ]]; then sign_args+=(--timestamp=none); fi
codesign "${sign_args[@]}" "$helpers_dir/SwitcherWatchdog"
codesign "${sign_args[@]}" --identifier com.steven.switcher "$app_dir"

print "$app_dir"
