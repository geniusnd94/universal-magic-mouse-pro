# Universal Magic Mouse Pro

A Vietnamese-language macOS menu bar utility for mapping gestures to conventional external mice. Originally developed around Logitech M650; the app detects external HID mouse models and supports per-device configuration. Version 2.0.0.

## Features

- Map side, middle, right and additional mouse buttons to macOS actions.
- Hold a mouse button and drag to switch Spaces, invoke Mission Control and more.
- Hold a mouse button while scrolling for horizontal scrolling or other wheel actions.
- Inertial scrolling, direction inversion, scroll speed and gesture thresholds.
- Device detection, separate settings profiles, a menu bar toggle and optional launch at login.

The project approximates selected trackpad and Magic Mouse gestures; it does not add a physical multitouch surface.

## Build from source

Requires macOS 13+ and Apple Command Line Tools or Xcode. Build from the repository folder:

    xcode-select --install  # if tools are not yet installed
    ./build.sh

The script compiles for the current Mac architecture into build/Universal Magic Mouse Pro.app and uses ad-hoc code signing. It does not install or start the app. The app is not Apple-notarized. Do not disable Gatekeeper or system security protections.

After inspecting the source, open the locally compiled app manually. To use gestures, grant its Accessibility permission in System Settings → Privacy & Security → Accessibility; input event access may also be required. To disable the utility, use the menu bar toggle or quit it, and remove its permission in System Settings. Launch at login is an optional setting; it writes a user-level LaunchAgent.

## Compatibility and privacy

The app intercepts mouse events and synthesizes system gestures or keyboard shortcuts. It uses undocumented macOS APIs (including SkyLight, CoreDock and private IOHID event functions). These are not guaranteed by Apple, can change between OS updates, and may not work on all versions or hardware. This project is not a Mac App Store-ready application. Other mouse utilities may conflict; test on a non-critical setup.

Settings and detected model identifiers are stored locally in UserDefaults. This source candidate removes the former disk diagnostic log and its machine-specific path; it contains no bundled user logs, preferences, compiled app binaries, or networking services. It uses local mouse events only for gesture handling and does not request keyboard event capture.

This independent project is not affiliated with, endorsed by, or sponsored by Apple or Logitech. Magic Mouse and the other product names are used descriptively; their respective owners retain their trademarks.

## Repository contents

- Sources/: Swift source (AppKit, SwiftUI, HID management and mouse gestures).
- build.sh: local build script.
- Info.plist: app metadata.
- generate_icon.swift and AppIcon.icns: locally generated app artwork and generator.
