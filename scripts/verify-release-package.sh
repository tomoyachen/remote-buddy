#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/scripts/architecture.sh"
: "${RELEASE_TAG:?Run release-metadata.sh first}"
work="$(mktemp -d "$root/.build/verify-package.XXXXXX")"
trap 'rm -rf "$work"' EXIT
pkgutil --expand-full "$root/dist/release/Remote_Buddy_${RELEASE_TAG}_macOS_${RELEASE_ARCH_LABEL}.pkg" "$work/expanded"
minimum_system_version="$(plutil -extract LSMinimumSystemVersion raw "$root/Resources/Info.plist")"
python3 - "$work/expanded/Distribution" "$BUILD_ARCH" "$minimum_system_version" <<'PYTHON'
import sys
import xml.etree.ElementTree as ET
distribution = ET.parse(sys.argv[1]).getroot()
options = distribution.find('options')
assert options is not None and options.get('hostArchitectures') == sys.argv[2], 'Installer architecture mismatch'
os_version = distribution.find('allowed-os-versions/os-version')
assert os_version is not None and os_version.get('min') == sys.argv[3], 'Installer minimum macOS version mismatch'
PYTHON
component="$work/expanded/RemoteBuddyPayload.pkg"
test -s "$work/expanded/Resources/ReadMe.html"
app="$component/Payload/Applications/Remote Buddy.app"
driver="$component/Payload/Library/Audio/Plug-Ins/HAL/RemoteBuddyMic.driver"
test -s "$app/Contents/MacOS/RemoteBuddy"
test -s "$driver/Contents/MacOS/RemoteBuddyMic"
test -x "$component/Scripts/postinstall"
cmp "$root/scripts/app-package/postinstall" "$component/Scripts/postinstall"
cmp "$root/scripts/driver-package/postinstall" "$component/Scripts/driver-postinstall"
cmp "$root/scripts/driver-package/preinstall" "$component/Scripts/preinstall"
cmp "$root/scripts/installation-common.sh" "$component/Scripts/installation-common.sh"
python3 "$root/scripts/verify-onboarding-resources.py" "$app/Contents/Resources"
codesign --verify --deep --strict "$app"
codesign --verify --deep --strict "$driver"
[[ "$(lipo -archs "$app/Contents/MacOS/RemoteBuddy")" == "$BUILD_ARCH" ]]
[[ "$(lipo -archs "$driver/Contents/MacOS/RemoteBuddyMic")" == "$BUILD_ARCH" ]]
[[ "$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")" == "$minimum_system_version" ]]
for binary in "$app/Contents/MacOS/RemoteBuddy" "$driver/Contents/MacOS/RemoteBuddyMic"; do
    binary_minimum="$(xcrun vtool -show-build "$binary" | awk '$1 == "minos" { print $2 }')"
    [[ "$binary_minimum" == "$minimum_system_version" ]] || {
        echo "Minimum macOS version mismatch in $binary: $binary_minimum (expected $minimum_system_version)." >&2
        exit 1
    }
done
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")" == "$RELEASE_COMMIT_COUNT" ]]
[[ "$(/usr/libexec/PlistBuddy -c 'Print :BuddyReleaseVersion' "$app/Contents/Info.plist")" == "$RELEASE_TAG" ]]
echo 'Verified architecture-specific app, HAL driver, minimum macOS version and installation scripts.'
