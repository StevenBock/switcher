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
    sign_identity=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -n 1)
fi
sign_identity=${sign_identity:--}
codesign --force --sign "$sign_identity" "$helpers_dir/SwitcherWatchdog"
codesign --force --sign "$sign_identity" --identifier com.steven.switcher "$app_dir"

print "$app_dir"
