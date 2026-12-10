#!/usr/bin/env bash
# Archive, notarize and staple Clearly, then build the Sparkle appcast.
# Usage: TEAM_ID=… NOTARY_PROFILE=… scripts/release.sh <version>
#
# Runs on the author's Mac only, never in CI. One-time setup:
#   1. Developer ID Application certificate in the login keychain.
#   2. Notary profile:
#        xcrun notarytool store-credentials <NOTARY_PROFILE> \
#          --apple-id <apple-id> --team-id <TEAM_ID>
#   3. Sparkle EdDSA keys (build the app once so Sparkle's tools exist):
#        .build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys
#      The private key stays in the login keychain; never commit it.
#      Paste the printed public key into App/Info.plist as SUPublicEDKey,
#      replacing REPLACE_WITH_generate_keys_PUBLIC_KEY.
#   4. Set SUFeedURL in App/Info.plist to the hosted appcast.xml.
# Before each release, set CFBundleShortVersionString to <version> and bump
# CFBundleVersion in App/Info.plist.
set -euo pipefail

die() { echo "release.sh: $*" >&2; exit 1; }

[ -z "${CI:-}" ] || die "refusing to run in CI; releases are signed on the author's Mac"
[ $# -eq 1 ] || die "usage: TEAM_ID=… NOTARY_PROFILE=… scripts/release.sh <version>"
version=$1
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version must look like 1.2.3, got '$version'"
[ -n "${TEAM_ID:-}" ] || die "TEAM_ID is not set (your Apple Developer team ID)"
[ -n "${NOTARY_PROFILE:-}" ] || die "NOTARY_PROFILE is not set (see the notarytool step at the top of this script)"

cd "$(dirname "$0")/.."
plist_version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" App/Info.plist)
[ "$plist_version" = "$version" ] \
  || die "App/Info.plist has version $plist_version; set it to $version first"
grep -q REPLACE_WITH_generate_keys_PUBLIC_KEY App/Info.plist \
  && die "SUPublicEDKey in App/Info.plist is still the placeholder (see step 3)"

derived=.build/DerivedData
out=.build/release/$version
archive=$out/Clearly.xcarchive
rm -rf "$out"
mkdir -p "$out"

xcodegen generate
xcodebuild archive -scheme Clearly -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath "$derived" \
  -archivePath "$archive" DEVELOPMENT_TEAM="$TEAM_ID"

cat >"$out/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>teamID</key><string>$TEAM_ID</string>
</dict>
</plist>
EOF
xcodebuild -exportArchive -archivePath "$archive" \
  -exportOptionsPlist "$out/ExportOptions.plist" -exportPath "$out/export"

app=$out/export/Clearly.app
ditto -c -k --keepParent "$app" "$out/notarize.zip"
xcrun notarytool submit "$out/notarize.zip" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
rm "$out/notarize.zip"

mkdir -p "$out/appcast"
ditto -c -k --keepParent "$app" "$out/appcast/Clearly-$version.zip"
"$derived/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast" "$out/appcast"

echo "Done: $out/appcast (upload Clearly-$version.zip and appcast.xml)"
