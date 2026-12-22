#!/bin/bash
set -euo pipefail

work="$RUNNER_TEMP/enet-testflight"
mkdir -p "$work"
version="$(cat VERSION)"
auth=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID"
      -authenticationKeyIssuerID "$ASC_ISSUER_ID" -allowProvisioningUpdates)

python3 - "$work/ExportOptions.plist" <<'PY'
import plistlib
import sys

with open(sys.argv[1], 'wb') as file:
    plistlib.dump({
        'destination': 'upload',
        'method': 'app-store-connect',
        'teamID': '5A44SB6CV6',
        'signingStyle': 'automatic',
        'manageAppVersionAndBuildNumber': False,
        'uploadSymbols': True,
    }, file)
PY

xcodebuild -project eNetRemote.xcodeproj -scheme 'eNet Remote macOS' -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$work/eNetRemote.xcarchive" \
  "${auth[@]}" CODE_SIGNING_ALLOWED=NO \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" MARKETING_VERSION="$version" archive
xcodebuild -exportArchive -archivePath "$work/eNetRemote.xcarchive" \
  -exportPath "$work/export" -exportOptionsPlist "$work/ExportOptions.plist" "${auth[@]}"
python3 scripts/asc.py wait --version "$version" --build "$BUILD_NUMBER" --platform MAC_OS
