#!/bin/bash
# Builds Stacker.app and installs it into ~/Applications, then opens it.
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "Apple's command line tools are missing. Run:  xcode-select --install"
  echo "then run this script again."
  exit 1
fi

APP="build/Stacker.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS"
echo "Compiling…"
swiftc -O -target "$(uname -m)-apple-macos13.0" -o "$APP/Contents/MacOS/Stacker" Sources/main.swift
cp Info.plist "$APP/Contents/Info.plist"
xattr -cr "$APP"
codesign --force --sign - "$APP"

echo "Installing to ~/Applications…"
pkill -x Stacker 2>/dev/null || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/Stacker.app"
cp -R "$APP" "$HOME/Applications/"

# Each build gets a new signature, so clear the old Accessibility grant and ask again.
tccutil reset Accessibility io.github.dgxai.stacker >/dev/null 2>&1 || true

open "$HOME/Applications/Stacker.app"
echo "Done. Look for the Stacker icon in the menu bar and allow Accessibility access when asked."
