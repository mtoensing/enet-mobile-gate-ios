#!/bin/bash
set -euo pipefail

umask 077
work="$RUNNER_TEMP/enet-testflight"
mkdir -p "$work"
version="$(cat VERSION)"
auth=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID"
      -authenticationKeyIssuerID "$ASC_ISSUER_ID" -allowProvisioningUpdates)

security find-certificate -c 'Apple Distribution:' -p "$SIGNING_KEYCHAIN_PATH" |
  openssl x509 -outform DER -out "$work/distribution.cer"
python3 scripts/asc.py prepare --macos --certificate "$work/distribution.cer" --output "$work/app.provisionprofile"
security cms -D -i "$work/app.provisionprofile" > "$work/profile.plist"
uuid="$(/usr/libexec/PlistBuddy -c 'Print :UUID' "$work/profile.plist")"
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$profiles"
profile="$profiles/$uuid.provisionprofile"
cp "$work/app.provisionprofile" "$profile"
echo "PROVISIONING_PROFILE_PATH=$profile" >> "$GITHUB_ENV"

openssl req -new -newkey rsa:2048 -nodes -subj '/CN=eNet Remote CI Installer' \
  -keyout "$work/installer.key" -out "$work/installer.csr" 2>/dev/null
python3 scripts/asc.py issue-installer "$work"
openssl x509 -inform DER -in "$work/installer.cer" -out "$work/installer.pem"
installer_password="$(openssl rand -hex 32)"
openssl pkcs12 -export -legacy -inkey "$work/installer.key" -in "$work/installer.pem" \
  -out "$work/installer.p12" -passout "pass:$installer_password"
security import "$work/installer.p12" -P "$installer_password" -A -k "$SIGNING_KEYCHAIN_PATH"
security set-key-partition-list -S apple-tool:,apple: -s -k "$SIGNING_KEYCHAIN_PASSWORD" "$SIGNING_KEYCHAIN_PATH" >/dev/null

python3 - "$work/ExportOptions.plist" <<'PY'
import plistlib
import sys

with open(sys.argv[1], 'wb') as file:
    plistlib.dump({
        'destination': 'upload',
        'method': 'app-store-connect',
        'teamID': '5A44SB6CV6',
        'signingStyle': 'manual',
        'signingCertificate': 'Apple Distribution',
        'installerSigningCertificate': 'Mac Installer Distribution',
        'provisioningProfiles': {'de.toensing.enetmobilegate': 'eNet Remote macOS CI App Store'},
        'manageAppVersionAndBuildNumber': False,
        'uploadSymbols': True,
    }, file)
PY

xcodebuild -project eNetRemote.xcodeproj -scheme 'eNet Remote macOS' -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$work/eNetRemote.xcarchive" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='Apple Distribution' \
  PROVISIONING_PROFILE_SPECIFIER='eNet Remote macOS CI App Store' \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" MARKETING_VERSION="$version" archive
xcodebuild -exportArchive -archivePath "$work/eNetRemote.xcarchive" \
  -exportPath "$work/export" -exportOptionsPlist "$work/ExportOptions.plist" "${auth[@]}"
python3 scripts/asc.py wait --version "$version" --build "$BUILD_NUMBER" --platform MAC_OS
