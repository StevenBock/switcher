#!/bin/zsh
set -euo pipefail

script_dir=${0:A:h}
project_dir=${script_dir:h}
$script_dir/build-app.sh
app_path="$project_dir/build/Switcher.app"
open "$app_path"
