#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
readonly team=C58CLY4K2U
readonly identity="Developer ID Application: Runkai Zhang ($team)"
readonly options=scripts/ExportOptions.plist

fail() { echo "Release failed: $*" >&2; exit 1; }

notarize=true
draft=false
profile=
while (( $# )); do
    case $1 in
        --skip-notarize) notarize=false ;;
        --draft-release) draft=true ;;
        --keychain-profile)
            [[ -n ${2:-} && $2 != -* ]] || fail "Missing keychain profile"
            profile=$2
            shift ;;
        *) fail "Unknown option: $1" ;;
    esac
    shift
done

if ! "$notarize" && "$draft"; then
    fail "Cannot draft a release with --skip-notarize"
fi
[[ ${DEVELOPMENT_TEAM-$team} == "$team" && ${TEAM_ID-$team} == "$team" ]] ||
    fail "Only signing team $team is allowed"
[[ $(plutil -extract teamID raw "$options") == "$team" ]] ||
    fail "Export must use team $team"
[[ -z ${XCODE_XCCONFIG_FILE:-} ]] || fail "Remove XCODE_XCCONFIG_FILE before signing"

credentials=(--keychain-profile "${profile:-rawr-notary}")
if "$notarize" && [[ -z $profile && -n ${APPLE_API_KEY:-}${APPLE_API_ISSUER:-}${APPLE_API_KEY_PATH:-} ]]; then
    [[ -n ${APPLE_API_KEY:-} && -n ${APPLE_API_ISSUER:-} && -f ${APPLE_API_KEY_PATH:-} ]] ||
        fail "Set APPLE_API_KEY, APPLE_API_ISSUER and a valid APPLE_API_KEY_PATH"
    credentials=(--key "$APPLE_API_KEY_PATH" --key-id "$APPLE_API_KEY" --issuer "$APPLE_API_ISSUER")
fi

mkdir -p build
work=$(mktemp -d "$PWD/build/release.XXXXXX")
archive=$work/Rawr.xcarchive
app=$work/export/Rawr.app
binary=$app/Contents/MacOS/Rawr

xcodebuild archive -project Rawr.xcodeproj -scheme Rawr -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$PWD/build/DerivedData" \
    -archivePath "$archive" ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM="$team" CODE_SIGN_IDENTITY="$identity" \
    OTHER_CODE_SIGN_FLAGS=--timestamp
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$options" -exportPath "$work/export"

codesign --verify --deep --strict --verbose=2 "$app"
signature=$(codesign -dv --verbose=4 "$app" 2>&1)
grep -Fx "TeamIdentifier=$team" <<< "$signature" || fail "Unexpected signing team"
grep -Fx "Authority=$identity" <<< "$signature" || fail "Unexpected signing certificate"
grep -E 'flags=.*runtime' <<< "$signature" || fail "Missing hardened runtime"

codesign -d --entitlements - --xml "$app" > "$work/entitlements.plist"
entitlements=$(cat "$work/entitlements.plist")
[[ $entitlements != *get-task-allow* ]] || fail "Export contains get-task-allow"
[[ $(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.app-sandbox' "$work/entitlements.plist") == true ]] ||
    fail "App Sandbox is disabled"
echo "App Sandbox enabled, get-task-allow absent"

archs=$(lipo -archs "$binary")
minos=$(xcrun vtool -show-build "$binary" | awk '$1 == "minos" { print $2 }')
echo "Architectures: $archs, minos: $minos"
[[ $archs == arm64 && $minos == 15.4 ]] || fail "Expected arm64 only with minos 15.4"

version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
dmg=$work/Rawr-$version.dmg
mkdir "$work/dmg"
ditto "$app" "$work/dmg/Rawr.app"
ln -s /Applications "$work/dmg/Applications"
hdiutil create -volname Rawr -srcfolder "$work/dmg" -format UDZO "$dmg"
codesign --sign "$identity" --timestamp "$dmg"
codesign --verify --deep --strict --verbose=2 "$dmg"

if "$notarize"; then
    xcrun notarytool submit "$dmg" "${credentials[@]}" --wait
    xcrun stapler staple "$dmg"
    spctl -a -t open --context context:primary-signature -vv "$dmg"
fi
echo "DMG: $dmg"
if "$draft"; then
    gh release create "v$version" "$dmg" --repo runkaiz/rawr --draft --title "Rawr $version" --target "$(git rev-parse HEAD)"
fi
