#!/bin/bash
# Builds build/Zabu-<version>.dmg to give to other people.
#
# Signs with a "Developer ID Application" certificate when there is one, and ad hoc otherwise.
# ZABU_SIGN_IDENTITY chooses between several. ZABU_NOTARY_PROFILE names a keychain profile made with
# `xcrun notarytool store-credentials`, and has Apple check the file.
set -euo pipefail
cd "$(dirname "$0")/.."

identities=$(security find-identity -v -p codesigning)
wanted=${ZABU_SIGN_IDENTITY:-Developer ID Application}
identity=$(grep -F -- "$wanted" <<<"$identities" | grep -F '"Developer ID Application:' | awk 'NR == 1 { print $2 }' || true)
if [ -n "${ZABU_SIGN_IDENTITY:-}" ] && [ -z "$identity" ]; then
  echo "error: ZABU_SIGN_IDENTITY is not a \"Developer ID Application\" certificate." >&2
  echo "An \"Apple Development\" certificate works on your own Macs only, and its name would be visible in the file." >&2
  exit 1
fi
if [ -n "${ZABU_NOTARY_PROFILE:-}" ] && [ -z "$identity" ]; then
  echo "error: Apple only notarizes apps signed with a \"Developer ID Application\" certificate." >&2
  exit 1
fi

work=build/dmg
rm -rf "$work"
mkdir -p "$work"
trap 'rm -rf "$work"' EXIT
# Beside build/Zabu.app, which may carry the signature macOS gave its permissions to.
ZABU_SIGN_IDENTITY=$identity ZABU_APP="$work/Zabu.app" scripts/build-app.sh
codesign --verify --strict "$work/Zabu.app"
if grep -rqaF -- "$HOME" "$work/Zabu.app"; then
  echo "error: the app contains the path of your home folder." >&2
  exit 1
fi

version=$(plutil -extract CFBundleShortVersionString raw Support/Info.plist)
dmg=build/Zabu-$version.dmg
ln -s /Applications "$work/Applications"
hdiutil create -quiet -ov -volname Zabu -srcfolder "$work" -format UDZO "$dmg"

if [ -n "$identity" ]; then codesign --sign "$identity" --timestamp "$dmg"; fi
if [ -n "${ZABU_NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$dmg" --keychain-profile "$ZABU_NOTARY_PROFILE" --wait
  xcrun stapler staple "$dmg"
else
  echo "note: not notarized. People have to allow the app in System Settings → Privacy & Security." >&2
fi
echo "$dmg"
echo "size   $(stat -f %z "$dmg")"
echo "sha256 $(shasum -a 256 "$dmg" | cut -d' ' -f1)"
