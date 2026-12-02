#!/bin/bash
set -euo pipefail
scripts/check-xcode.sh
: "${ASC_KEY_ID:?Missing API key ID}"
: "${ASC_ISSUER_ID:?Missing API issuer ID}"
: "${ASC_KEY_PATH:?Missing private key file}"
: "${PROVISIONING_PROFILE_PATH:?Missing App Store provisioning profile}"
: "${BUILD_NUMBER:?Missing unique build number}"
work="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/enet-testflight"
mkdir -p "$work"
version="$(cat VERSION)"
python3 - "$work/ExportOptions.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], 'wb') as f:
    plistlib.dump({'destination': 'upload', 'method': 'app-store-connect', 'teamID': '5A44SB6CV6',
        'signingStyle': 'manual', 'signingCertificate': 'Apple Distribution',
        'provisioningProfiles': {'de.toensing.enetmobilegate': 'eNet Remote CI App Store'},
        'manageAppVersionAndBuildNumber': False, 'uploadSymbols': True}, f)
PY
xcodebuild -project eNetRemote.xcodeproj -scheme 'eNet Remote' -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$work/eNetRemote.xcarchive" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='Apple Distribution' \
  PROVISIONING_PROFILE_SPECIFIER='eNet Remote CI App Store' \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" MARKETING_VERSION="$version" archive
python3 scripts/check-archive-sdk.py "$work/eNetRemote.xcarchive"
xcodebuild -exportArchive -archivePath "$work/eNetRemote.xcarchive" \
  -exportPath "$work/export" -exportOptionsPlist "$work/ExportOptions.plist" \
  -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" -allowProvisioningUpdates
python3 scripts/asc.py wait --version "$version" --build "$BUILD_NUMBER"
