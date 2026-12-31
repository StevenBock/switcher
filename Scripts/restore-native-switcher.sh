#!/bin/zsh
set -euo pipefail

script_dir=${0:A:h}
project_dir=${script_dir:h}
app_path="$project_dir/build/Switcher.app"

if [[ ! -x "$app_path/Contents/MacOS/Switcher" ]]; then
    "$script_dir/build-app.sh"
fi

"$app_path/Contents/MacOS/Switcher" --restore-native-switcher
print "Native Cmd+Tab restored"
