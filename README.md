# Switcher

A personal macOS utility that replaces the application-level `Cmd+Tab` switcher with a Windows-style, individual-window switcher. It is intentionally built for local use rather than App Store distribution.

## Behavior

- Hold Command and press Tab to move forward through windows.
- Hold Command and press Shift+Tab to move backward.
- While the switcher is open, Right or Down moves forward and Left or Up moves backward.
- Release Command to activate the selected window.
- Move the pointer over a window to highlight it, then click it to open it immediately—even while Command remains held.
- The highlight stays on the window the keys selected until the pointer moves a few points, so a small nudge of the mouse changes nothing.
- Moving the pointer off a window into empty space, or out of the switcher, returns the highlight to the window the keys last selected.
- Press Escape to cancel.
- Other Command shortcuts, such as `Cmd+Q`, do nothing while the switcher is open, so they can't reach the app behind it. Screenshot shortcuts still work.
- Click outside the switcher to cancel and keep the window you clicked.
- Minimized windows are restored when selected.
- Window thumbnails appear when Screen Recording permission is enabled; app icons are used otherwise.
- Hover over a running Dock app with two or more windows to open a clickable window-preview panel.
- Move from the Dock icon into the panel without losing it; the panel closes shortly after leaving both areas.
- Dock previews keep a stable per-app order while Cmd+Tab continues to use most-recently-used order.
- Click a preview's close button to use that window's native close action, including normal unsaved-changes prompts. The panel stays open with the remaining windows.

Window metadata, icons, and previews are refreshed in the background. Each visible switcher session uses
one frozen cache snapshot, avoiding thumbnail or icon pop-in while you are choosing a window. Only the
front app's focused window is read at the moment you press `Cmd+Tab`, so a window you just clicked, opened,
or closed is taken into account. An app that is too busy to answer keeps its windows and its place in the list.

Switcher disables the native symbolic `Cmd+Tab` hotkeys while it is running, then registers `Cmd+Tab` and `Cmd+Shift+Tab` as application hot keys. Dedicated Core Graphics event taps handle held-Command sessions, arrow navigation, and pointer interaction. Switcher monitors the taps and reenables them if macOS disables them. If startup or recovery fails, normal Cmd+Tab is restored rather than left inactive. Normal exit also restores the native shortcuts, and a small watchdog process restores them if Switcher crashes or is force-quit. Only one copy can own Cmd+Tab, so opening another copy quits the one that is running.

Dock previews use a separate passive pointer monitor. Dock Accessibility inspection runs on a serial background queue, so continuous pointer movement cannot stall the event taps that own Cmd+Tab. The status menu can turn Dock previews off without affecting keyboard switching.

## Requirements

- macOS 14 or later
- Xcode and its command-line tools
- Accessibility permission for Switcher
- Optional Screen Recording permission for live window previews

## Build and run

```sh
Scripts/run-app.sh
```

The build script creates `build/Switcher.app`. It signs with a Developer ID Application certificate, or an Apple Development one if there is none, so macOS can associate privacy permissions with a stable signature; if neither is available, it falls back to ad-hoc signing. Override the identity when needed:

```sh
SIGN_IDENTITY="Apple Development: Your Name (TEAMID)" Scripts/build-app.sh
```

For a release build:

```sh
CONFIGURATION=release Scripts/build-app.sh
```

The compiled app is written to `build/Switcher.app`. Swift build artifacts are kept under `.build` and `.build-app`; all three generated directories are ignored by Git.

### Install and launch at login

```sh
Scripts/install-app.sh
```

This builds a release, quits any running Switcher, installs it to `~/Applications/Switcher.app` (override with `INSTALL_DIR`), and opens it. Then choose **Launch at Login** from the menu-bar icon. The toggle registers the app with `SMAppService`; it appears under System Settings → General → Login Items. The toggle is disabled for copies running outside `/Applications` or `~/Applications`, so a development build can't take over the login item.

Without either certificate, builds are ad-hoc signed. macOS then treats every build as a new app, so each install resets and re-requests Accessibility permission. Signing in to Xcode with an Apple ID creates a free Apple Development certificate that `build-app.sh` picks up automatically. Permissions then persist across installs.

## First launch

1. Click **Open Privacy & Security** in the setup window.
2. Enable Switcher in **Privacy & Security → Accessibility**.
3. Use the menu-bar icon and choose **Enable Window Previews…** to grant Screen Recording permission.
4. If macOS asks for a restart after granting Screen Recording, quit and reopen Switcher.

Accessibility is mandatory because it enables global keyboard interception, window enumeration, and activation. Screen Recording is optional.

## Development

Run the tests with:

```sh
swift test
```

Render the switcher with sample data, without granting permissions or affecting a copy that is already running:

```sh
build/Switcher.app/Contents/MacOS/Switcher --demo
```

If the native macOS switcher ever remains disabled after a system or development failure, restore it with:

```sh
Scripts/restore-native-switcher.sh
```

The app is split into a testable state core and AppKit services:

- `WindowOrdering` maintains MRU order.
- `SelectionState` owns forward/backward selection and wrapping.
- `SwitcherSession` decides what each key does while Command is held, and when the session ends.
- `KeyboardInterceptor` owns the global event tap.
- `SingleInstance` quits an older copy when a new one opens.
- `WindowRepository` discovers Accessibility windows.
- `SwitcherPanelController` renders the non-activating overlay.
- `DockHoverMonitor` identifies the running Dock app under the pointer.
- `DockPreviewPanelController` renders app-specific previews beside the Dock.
- `ThumbnailProvider` captures optional ScreenCaptureKit previews.
- `WindowActivator` restores and focuses the selected window.
- `WindowCloser` presses the selected window's native Accessibility close control.

Repository layout:

- `Sources/Switcher` — AppKit application and macOS integration
- `Sources/SwitcherCore` — platform-light selection and ordering state
- `Sources/SwitcherWatchdog` — crash recovery helper
- `Tests/SwitcherCoreTests` — unit tests for state behavior
- `Tests/SwitcherTests` — unit tests for the AppKit side, without event taps or hot keys
- `Scripts` — build, run, install, and native-switcher recovery commands
- `Resources/Info.plist` — application bundle metadata

## Implementation note

Replacing macOS's built-in `Cmd+Tab` shortcut requires the private `CGSSetSymbolicHotKeyEnabled` API. Dock previews also depend on the Dock process's unsupported Accessibility element structure. Both choices are acceptable for this personal utility, but either may require adjustment after a future macOS update. This is also why the project is not intended for App Store submission.

## Current scope

This first version intentionally targets a single personal machine. Some applications expose incomplete Accessibility information, and exact cross-Space activation remains dependent on the application's behavior and the macOS “switch to a Space with open windows” preference.
