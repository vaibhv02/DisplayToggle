# DisplayToggle

A tiny personal macOS menu bar app that disables and re-enables external displays **without unplugging the cable**.

Tested on an Apple Silicon (M4) MacBook, macOS 26.6, with an HDMI monitor connected through a USB-C dock.

## Features
- Menu bar menu listing every external display: **Disable** / **Enable**
- Global shortcut **⌃⌥⌘D**: re-enables a display you turned off, otherwise turns off the first external display
- Launch at Login
- Safety: never disables the built-in display or the last active display

## Build & install
Needs only the Xcode Command Line Tools (`swiftc`).

```sh
./build.sh   # builds build/DisplayToggle.app and copies it to ~/Applications
```

## Test tool
```sh
swiftc -O spike.swift -o spike
./spike list          # show display IDs
./spike off <id>      # disable a display
./spike on <id>       # re-enable it
```

## Recovery
If a display ever stays off, unplug and replug its cable, or run `./spike on <id>` (`./spike list` shows the ID). A reboot also restores it.

## Caveat
Uses the private, undocumented SkyLight function `SLSConfigureDisplayEnabled`. A macOS update could break it. Not for App Store distribution.
