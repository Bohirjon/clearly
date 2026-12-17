#!/usr/bin/env bash
# Build Clearly signed with a self-signed certificate, then the Sparkle appcast.
# Usage: scripts/release.sh <version>
#
# Runs on the author's Mac only, never in CI. One-time setup:
#   1. Self-signed certificate in the login keychain: Keychain Access ›
#      Certificate Assistant › Create a Certificate. Name "Clearly Self-Signed",
#      Identity Type "Self-Signed Root", Certificate Type "Code Signing";
#      tick "Let me override defaults" and set Validity Period to 3650 days.
#      Keep this certificate: a new one makes macOS forget Full Disk Access.
#   2. Sparkle EdDSA keys (build the app once so Sparkle's tools exist):
#        .build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
#      The private key stays in the login keychain; never commit it.
#      Paste the printed public key into App/Info.plist as SUPublicEDKey,
#      replacing REPLACE_WITH_generate_keys_PUBLIC_KEY.
# Before each release, set CFBundleShortVersionString to <version> and bump
# CFBundleVersion in App/Info.plist.
set -euo pipefail

die() { echo "release.sh: $*" >&2; exit 1; }

[ -z "${CI:-}" ] || die "refusing to run in CI; releases are signed on the author's Mac"
[ $# -eq 1 ] || die "usage: scripts/release.sh <version>"
version=$1
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version must look like 1.2.3, got '$version'"
identity="Clearly Self-Signed"
security find-identity -p codesigning | grep -q "\"$identity\"" \
  || die "no code signing identity '$identity' in the keychain (see step 1)"

cd "$(dirname "$0")/.."
plist_version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" App/Info.plist)
[ "$plist_version" = "$version" ] \
  || die "App/Info.plist has version $plist_version; set it to $version first"
grep -q REPLACE_WITH_generate_keys_PUBLIC_KEY App/Info.plist \
  && die "SUPublicEDKey in App/Info.plist is still the placeholder (see step 2)"

derived=.build/DerivedData
out=.build/release/$version
archive=$out/Clearly.xcarchive
rm -rf "$out"
mkdir -p "$out"

xcodegen generate
xcodebuild archive -scheme Clearly -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$derived" \
  -archivePath "$archive" CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$identity" \
  DEVELOPMENT_TEAM=

app=$archive/Products/Applications/Clearly.app
# Re-sign Sparkle's helpers, inside out (Sparkle's manual signing steps)
sparkle=$app/Contents/Frameworks/Sparkle.framework
sign() { codesign -f -s "$identity" -o runtime "$@"; }
sign "$sparkle/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$sparkle/Versions/B/XPCServices/Downloader.xpc"
sign "$sparkle/Versions/B/Autoupdate"
sign "$sparkle/Versions/B/Updater.app"
sign "$sparkle"
sign --preserve-metadata=entitlements "$app"
codesign --verify --deep --strict "$app"

mkdir -p "$out/appcast"
ditto -c -k --keepParent "$app" "$out/appcast/Clearly-$version.zip"
"$derived/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast" \
  --download-url-prefix "https://github.com/Bohirjon/clearly/releases/download/v$version/" \
  "$out/appcast"

echo "Done. To publish:"
echo "  gh release create v$version $out/appcast/Clearly-$version.zip $out/appcast/appcast.xml"
