# DisplayToggle

A tiny macOS menu bar app that **turns an external display off and back on without unplugging the cable**.

> **Personal project.** I built this for my own setup and I'm sharing it because building it was fun and the idea might be useful or interesting to someone else. It is not a polished product, there is no support, and it comes with no guarantees. Read [Things to be aware of](#things-to-be-aware-of) before using it.

## Why I built it

My one external monitor is shared between my personal MacBook Air, my work Mac and a PS5. The Air connects through a USB-C dock over HDMI. When I switch the monitor's input to the PS5, the Air still thinks the monitor is connected, so windows and apps stay stuck on a screen I can't see, and the only fix was physically unplugging the cable.

DisplayToggle fixes that with one shortcut: the Mac "disconnects" the display in software, everything moves back to the laptop screen, and the same shortcut brings the monitor back later.

Paid apps like BetterDisplay Pro can do this too; this is a small DIY version of that one feature.

## Features

- Menu bar icon listing every connected external display, with **Disable** / **Enable** for each
- Global shortcut **⌃⌥⌘D** (Control-Option-Command-D): re-enables a display you turned off, otherwise turns off the first external display
- **Launch at Login** option
- Safety checks: it never disables the built-in display, and never disables the last active display
- Remembers which display it turned off, even if you quit and reopen the app

## Requirements

- A Mac with macOS 13 Ventura or newer. Tested only on an Apple Silicon (M4) MacBook Air running macOS 26.6 (see below)
- Xcode Command Line Tools (for the `swiftc` compiler). Full Xcode is **not** needed

Install the Command Line Tools if you don't have them:

```sh
xcode-select --install
```

## Build and install

```sh
git clone https://github.com/vaibhv02/DisplayToggle.git
cd DisplayToggle
./build.sh
```

`build.sh` compiles the app, signs it ad hoc for your own Mac, and copies it to `~/Applications/DisplayToggle.app`. Open it from there; a display icon appears in the menu bar (there's no Dock icon).

Because you build it yourself on your own Mac, you don't get the "app from an unidentified developer" warning that downloaded apps trigger.

## Using it

- Click the menu bar icon → **Disable "&lt;your monitor&gt;"**. Windows move to your other screen(s), and the monitor goes to sleep or shows "no signal".
- Click the icon again → **Enable "&lt;your monitor&gt;"** to bring it back with its previous position and resolution.
- Or press **⌃⌥⌘D** to toggle.
- While a display is off, the menu bar icon changes to a warning badge so you don't forget.

## Test tool (optional)

`spike.swift` is the small command-line tool I used to test the idea before building the app. It's handy for troubleshooting:

```sh
swiftc -O spike.swift -o spike
./spike list          # show all displays and their IDs
./spike off <id>      # turn a display off
./spike on <id>       # turn it back on
```

## If a display stays off

Any of these brings it back:

1. Choose **Enable** in the menu, or press ⌃⌥⌘D
2. Unplug and replug the monitor's cable
3. Run `./spike on <id>` (use `./spike list` first to find the ID)
4. Restart the Mac

## Things to be aware of

- **It uses a private, undocumented macOS function** (`SLSConfigureDisplayEnabled` from Apple's SkyLight framework). Apple doesn't support it, and any macOS update could change or break it. If that happens, the app shows an error instead of doing anything.
- **Tested on one setup only:** an M4 MacBook Air on macOS 26.6, with a Dell monitor connected over HDMI through a UGREEN USB-C dock. It should work with any monitor connected by HDMI, DisplayPort, USB-C or Thunderbolt, but I haven't tried other Macs, Intel Macs or older macOS versions.
- **Probably won't work with** DisplayLink docks or adapters, AirPlay displays or Sidecar (iPad), because they connect differently.
- **Don't use it alongside another display manager's disconnect feature** (for example BetterDisplay); two apps changing the display configuration at once can conflict. Brightness/volume apps like MonitorControl are fine.
- **With several external monitors,** the shortcut always picks the first one macOS lists; use the menu to choose a specific one.
- **It can't go in the App Store** (private APIs aren't allowed there), and it isn't signed or notarized for distribution. Building it yourself is the intended way to use it.
- **Use at your own risk.** It worked reliably for me, but it changes your display configuration, so save your work before trying it the first time.

## Uninstall

1. Turn off **Launch at Login** in the menu, then **Quit DisplayToggle**
2. Delete `~/Applications/DisplayToggle.app`
3. Optionally remove its saved settings: `defaults delete local.personal.DisplayToggle`

## How it works (for the curious)

The whole app is one Swift file (`DisplayToggle.swift`, about 250 lines) using AppKit for the menu bar, Carbon for the global shortcut, and Core Graphics display APIs. To turn a display off, it opens a display configuration transaction (`CGBeginDisplayConfiguration`), marks the display as disabled with the private SkyLight call, and commits it (`CGCompleteDisplayConfiguration`). macOS then treats the display as disconnected. A disabled display disappears from the system's display list, so the app saves its ID beforehand so it can turn it back on.
