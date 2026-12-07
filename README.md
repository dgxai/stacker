# Stacker

A small menu bar app for macOS 13 or later that arranges your open windows.

![Stacker arranging three windows](docs/screenshot.png)

- **Portrait screen:** stacks your three frontmost windows top to bottom in equal thirds.
- **Landscape screen:** places them side by side in equal thirds, or uses another layout from the menu.
- **More than one screen:** each action works on the screen with your active window, and "Arrange every screen" does all of them at once.

## Install

Stacker is shared as source code, which you build on your own Mac with one command. It takes about a minute.

1. Download this project: click the green **Code** button at the top of this page, then **Download ZIP**, and double-click the ZIP to unzip it.
2. Open **Terminal** (press Command-Space and type Terminal).
3. If you have never installed Apple's developer tools, run `xcode-select --install` and click Install. This takes a few minutes and is needed only once.
4. Drag the unzipped folder onto the Terminal window after typing `cd ` (with a space), press Return, then run:

   ```
   bash build.sh
   ```

5. When macOS asks, open **System Settings → Privacy & Security → Accessibility** and turn on **Stacker**. Moving other apps' windows needs this permission.

The app is installed to `~/Applications/Stacker.app`. Turn on **Launch at login** in its menu to keep it running.

## Using it

Click the menu bar icon (a rectangle split in two).

| Menu item | Shortcut | What it does |
|---|---|---|
| Stack 3 windows top to bottom / Place 3 windows side by side | ⌃⌥0 | Equal thirds, direction picked from the screen's orientation |
| Vertical layouts | | Three equal rows, two equal rows, or a half on top with two quarters |
| Horizontal layouts | | Three equal columns, a wide center column, or two-thirds and one-third |
| Move focused window to top/middle/bottom third | ⌃⌥1, ⌃⌥2, ⌃⌥3 | Puts just the active window into one third (left/center/right on a landscape screen) |
| Gaps between windows | | Adds a small margin around each window |

Stacker uses your frontmost windows on that screen and keeps their current top-to-bottom order, so applying a layout twice doesn't shuffle them. Minimized and full-screen windows are skipped. A few apps (Terminal, for example) resize in steps, so they may stop a few pixels short of their slot.

## Privacy and permissions

Stacker needs Accessibility permission only to move and resize other apps' windows. It doesn't read what's inside your windows, collect any data, or connect to the internet.

## Uninstall

1. Choose **Quit** from Stacker's menu.
2. Delete `~/Applications/Stacker.app`.
3. In **System Settings → Privacy & Security → Accessibility**, select Stacker and click the minus button.

## Rebuilding

Run `bash build.sh` again after any change. It replaces the installed app and asks for Accessibility access again, because each build has a new signature.

## Contributing

Bug reports and ideas are welcome in [Issues](../../issues). Pull requests are welcome too.

## License

MIT. See [LICENSE](LICENSE).
