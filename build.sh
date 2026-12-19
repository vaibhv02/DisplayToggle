#!/bin/zsh
# Build DisplayToggle.app and install it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

APP=build/DisplayToggle.app
rm -rf build
mkdir -p "$APP/Contents/MacOS"
swiftc -O -swift-version 5 DisplayToggle.swift -o "$APP/Contents/MacOS/DisplayToggle"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"

mkdir -p ~/Applications
rm -rf ~/Applications/DisplayToggle.app
cp -R "$APP" ~/Applications/
echo "Installed: ~/Applications/DisplayToggle.app"
