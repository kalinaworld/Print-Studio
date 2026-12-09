#!/bin/bash
# Builds Print Studio Kalina (v.RG) and installs it to ~/Applications/Print Studio Kalina (v.RG).app
# The build folder lives outside Dropbox so Dropbox does not sync thousands of build files.
set -euo pipefail
cd "$(dirname "$0")"

SCRATCH="$HOME/Library/Caches/PrintStudioKalinaRG-build"
APP="$HOME/Applications/Print Studio Kalina (v.RG).app"

echo "Building (the first build compiles the color engine, give it a minute)..."
swift build -c release --build-system native --scratch-path "$SCRATCH"
BIN="$(swift build -c release --build-system native --scratch-path "$SCRATCH" --show-bin-path)/P900Print"

mkdir -p "$HOME/Applications"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/P900Print"
cp Info.plist "$APP/Contents/Info.plist"
# The version (0.1, 0.2...) is set by hand in Info.plist. The build number is the commit count,
# so it goes up with every change. A copy without git history (a downloaded zip) keeps the number in Info.plist.
if BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null)"; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
fi
VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Translations: one folder per language, each with a Localizable.strings.
cp -R Localization/*.lproj "$APP/Contents/Resources/"
codesign --force --deep --sign - "$APP"

echo ""
echo "Installed: $APP (version $VERSION, build $BUILD)"
if [ "${1:-}" = "--open" ]; then open "$APP"; fi
