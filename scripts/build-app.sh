#!/bin/bash
# Builds build/Zabu.app. Set ZABU_SIGN_IDENTITY to a code signing identity so macOS keeps the app's permissions
# between builds, and ZABU_APP to put the app somewhere else.
set -euo pipefail
cd "$(dirname "$0")/.."

# The default build system compiles MLX's shaders, which needs Xcode's Metal Toolchain. The native one skips them, and
# the app ships the shaders MLX publishes instead.
build=(swift build --build-system native -c release --arch arm64 --product Zabu)
"${build[@]}"
bin=$("${build[@]}" --show-bin-path)
metallib=$(scripts/fetch-metallib.sh)

app=${ZABU_APP:-build/Zabu.app}
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Zabu" "$app/Contents/MacOS/"
cp -R "$bin/Zabu_ZabuCore.bundle" "$bin/Zabu_ZabuSpeech.bundle" "$app/Contents/Resources/"
cp -c "$metallib" "$app/Contents/Resources/mlx.metallib"
# MLX looks next to the binary.
ln -s ../Resources/mlx.metallib "$app/Contents/MacOS/mlx.metallib"
cp Support/Info.plist "$app/Contents/"
cp -R Support/AppIcon.icns Support/en.lproj Support/th.lproj "$app/Contents/Resources/"
cp LICENSE Licenses/Apache-2.0.txt Licenses/THIRD-PARTY.txt "$app/Contents/Resources/"

if [ -z "${ZABU_SIGN_IDENTITY:-}" ]; then
  echo "note: ad-hoc signature. After each rebuild macOS may ask for Accessibility and Microphone access again." >&2
fi
# The compiler leaves the path of this folder in the program, and with it the name of whoever built it. Nothing reads
# those files in the app, so the path is replaced by one of the same length.
P=$PWD perl -0777 -pi -e '$p = $ENV{P}; $q = substr("/zabu" . "/" x length $p, 0, length $p); s/\Q$p\E/$q/g' "$app/Contents/MacOS/Zabu"

# The same protection in every build, so that what is tested is what other people get.
options=(--force --options runtime --entitlements Support/Zabu.entitlements)
if security find-identity -v -p codesigning | grep -F -- "${ZABU_SIGN_IDENTITY:-none}" | grep -qF '"Developer ID Application:'; then
  options+=(--timestamp)
fi
codesign "${options[@]}" --sign "${ZABU_SIGN_IDENTITY:--}" "$app"
echo "$app"
