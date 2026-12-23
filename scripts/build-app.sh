#!/bin/bash
# Builds build/Zabu.app. Set ZABU_SIGN_IDENTITY to a code signing identity so macOS keeps the app's permissions
# between builds.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64 --product Zabu
bin=$(swift build -c release --arch arm64 --product Zabu --show-bin-path)

app=build/Zabu.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Zabu" "$app/Contents/MacOS/"
cp -R "$bin/Zabu_ZabuCore.bundle" "$app/Contents/Resources/"
cp Support/Info.plist "$app/Contents/"
cp Support/AppIcon.icns "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/"

if [ -z "${ZABU_SIGN_IDENTITY:-}" ]; then
  echo "note: ad-hoc signature. After each rebuild macOS may ask for Accessibility and Microphone access again." >&2
fi
codesign --force --sign "${ZABU_SIGN_IDENTITY:--}" "$app"
echo "$app"
