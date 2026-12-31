#!/bin/zsh
set -euo pipefail

# Builds a release Switcher.app and installs it to ~/Applications, the stable copy that
# "Launch at Login" registers. Rebuilding in build/ never touches the installed copy.

script_dir=${0:A:h}
project_dir=${script_dir:h}
install_dir=${INSTALL_DIR:-$HOME/Applications}
installed_app="$install_dir/Switcher.app"

CONFIGURATION=release "$script_dir/build-app.sh"
built_app="$project_dir/build/Switcher.app"

# Stop any running Switcher (installed or dev build). Its watchdog restores native Cmd+Tab,
# and the new instance repairs the shortcut state on launch as well.
if pgrep -x Switcher >/dev/null; then
    pkill -x Switcher || true
    for _ in {1..50}; do
        pgrep -x Switcher >/dev/null || break
        sleep 0.1
    done
    pkill -9 -x Switcher 2>/dev/null || true
fi

mkdir -p "$install_dir"
previous_signature=$(codesign -dv "$installed_app" 2>&1 || true)
rm -rf "$installed_app"
ditto "$built_app" "$installed_app"

# An ad-hoc signature changes with every build, so macOS no longer honors a grant given to an
# ad-hoc build. Clear the stale entry so the permission prompt appears cleanly. Checking the
# previous copy too covers the first install after switching to a certificate.
signature_info=$(codesign -dv "$installed_app" 2>&1 || true)
if [[ "$previous_signature$signature_info" == *"Signature=adhoc"* ]]; then
    tccutil reset Accessibility com.steven.switcher >/dev/null 2>&1 || true
    print "Signature changed: re-grant Accessibility (and Screen Recording if used) after this install."
fi

open "$installed_app"
print "Installed $installed_app"
