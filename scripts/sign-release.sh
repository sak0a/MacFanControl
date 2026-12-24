#!/bin/bash
# Called only by the protected macOS release job. Never use a developer's login keychain.
set -euo pipefail
: "${CSC_LINK:?Missing CSC_LINK}" "${CSC_KEY_PASSWORD:?Missing CSC_KEY_PASSWORD}"
: "${APPLE_TEAM_ID:?Missing expected APPLE_TEAM_ID}"
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]
: "${APPLE_API_KEY:?Missing APPLE_API_KEY}" "${APPLE_API_KEY_ID:?Missing APPLE_API_KEY_ID}" "${APPLE_API_ISSUER:?Missing APPLE_API_ISSUER}"
[[ "${GITHUB_ACTIONS:-}" == true && "${GITHUB_REF:-}" == refs/heads/main && "$(uname -s)" == Darwin ]]
umask 077
app="$PWD/build/MacFanControl.app"
helper="$app/Contents/MacOS/com.laurinfrank.MacFanControl.helper"
test -x "$helper"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
tmp="$(mktemp -d "${RUNNER_TEMP:?}/macfan-sign.XXXXXXXX")"
keychain="$tmp/signing.keychain-db"
mount="$tmp/mounted"
cleanup() {
  set +e
  [[ ! -d "$mount" ]] || hdiutil detach "$mount" >/dev/null 2>&1
  security delete-keychain "$keychain" >/dev/null 2>&1
  /bin/rm -rf "$tmp"
}
trap cleanup EXIT
printf '%s' "$CSC_LINK" | /usr/bin/base64 -D > "$tmp/developer.p12"
printf '%s\n' "$APPLE_API_KEY" > "$tmp/notary.p8"
unset CSC_LINK APPLE_API_KEY
password="$(openssl rand -hex 32)"
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 3600 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$tmp/developer.p12" -k "$keychain" -P "$CSC_KEY_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
unset CSC_KEY_PASSWORD
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
unset password
/bin/rm "$tmp/developer.p12"
identity="$(security find-identity -v -p codesigning "$keychain" | awk '/"Developer ID Application: / {print $2}')"
[[ "$identity" =~ ^[0-9A-Fa-f]{40}$ ]] || { echo 'Expected exactly one valid Developer ID Application identity.' >&2; exit 1; }
sign() {
  codesign --force --keychain "$keychain" --sign "$identity" --timestamp --options runtime --identifier "$2" "$1"
}
verify_team() {
  local actual
  actual="$(codesign -dv --verbose=4 "$1" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
  [[ "$actual" == "$APPLE_TEAM_ID" ]] || { echo 'Unexpected Developer ID team.' >&2; exit 1; }
}
notarize() {
  local json="$tmp/submission.json"
  xcrun notarytool submit "$1" --key "$tmp/notary.p8" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER" --wait --timeout 20m --output-format json > "$json"
  [[ "$(plutil -extract status raw -o - "$json")" == Accepted ]] || { echo 'Apple did not accept the notarization submission.' >&2; exit 1; }
}
# Sign from inside out rather than deep-signing the outer container.
sign "$helper" "com.laurinfrank.MacFanControl.helper.signed-v1"
sign "$app" "com.laurinfrank.MacFanControl"
verify_team "$helper"
verify_team "$app"
[[ "$(codesign -dv --verbose=4 "$helper" 2>&1 | sed -n 's/^Identifier=//p')" == "com.laurinfrank.MacFanControl.helper.signed-v1" ]]
[[ "$(codesign -dv --verbose=4 "$app" 2>&1 | sed -n 's/^Identifier=//p')" == "com.laurinfrank.MacFanControl" ]]
codesign --verify --strict "$helper"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$tmp/app.zip"
notarize "$tmp/app.zip"
xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute "$app"
staging="$tmp/staging"
mkdir -p "$staging" dist
ditto "$app" "$staging/MacFanControl.app"
ln -s /Applications "$staging/Applications"
name="MacFanControl-$version-arm64.dmg"
hdiutil create -quiet -volname MacFanControl -srcfolder "$staging" -format UDZO "dist/$name"
codesign --force --keychain "$keychain" --sign "$identity" --timestamp "dist/$name"
verify_team "dist/$name"
codesign --verify --strict "dist/$name"
notarize "dist/$name"
xcrun stapler staple "dist/$name"
xcrun stapler validate "dist/$name"
spctl --assess --type open --context context:primary-signature "dist/$name"
mkdir -p "$mount"
hdiutil attach -quiet -nobrowse -readonly -mountpoint "$mount" "dist/$name"
codesign --verify --deep --strict "$mount/MacFanControl.app"
xcrun stapler validate "$mount/MacFanControl.app"
spctl --assess --type execute "$mount/MacFanControl.app"
hdiutil detach "$mount" >/dev/null
[[ ! -d "$mount" ]] || rmdir "$mount"
(cd dist && shasum -a 256 "$name" > "$name.sha256")
