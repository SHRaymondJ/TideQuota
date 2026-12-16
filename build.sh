#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
args=( -project TideQuota.xcodeproj -scheme TideQuota -configuration Release
   -destination 'platform=macOS,arch=arm64' -derivedDataPath "$PWD/build/Derived"
   "CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO" "CODE_SIGN_STYLE=Manual" "CODE_SIGN_IDENTITY=-" "DEVELOPMENT_TEAM=" )
if [ -n "${TIDE_APP_ID_VALUE:-}" ]; then args+=( "TIDE_APP_ID=$TIDE_APP_ID_VALUE" ); fi
xcodebuild "${args[@]}" build
app="$PWD/build/Derived/Build/Products/Release/TideQuota.app"
codesign --verify --deep --strict "$app"
echo "$app"
