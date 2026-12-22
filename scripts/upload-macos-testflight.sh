#!/bin/bash
set -euo pipefail

umask 077
work="$RUNNER_TEMP/enet-testflight"
mkdir -p "$work"
version="$(cat VERSION)"
app_id="$(python3 scripts/asc.py ensure-macos --version "$version")"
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

umask 022
xcodebuild -project eNetRemote.xcodeproj -scheme 'eNet Remote macOS' -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$work/eNetRemote.xcarchive" \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY='Apple Distribution' \
  PROVISIONING_PROFILE_SPECIFIER='eNet Remote macOS CI App Store' \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" MARKETING_VERSION="$version" archive
app="$work/eNetRemote.xcarchive/Products/Applications/eNet Remote.app"
architectures="$(lipo -archs "$app/Contents/MacOS/eNet Remote")"
for architecture in arm64 x86_64; do
  if [[ " $architectures " != *" $architecture "* ]]; then
    echo "Missing $architecture in the Mac app: $architectures" >&2
    exit 1
  fi
done
chmod -R a+rX "$app"
if [[ -n "$(find "$app" -type f ! -perm -004 -print -quit)" ]]; then
  echo 'The Mac App Store package contains a file that other users cannot read.' >&2
  exit 1
fi
codesign --verify --deep --strict "$app"
umask 077
if [[ "${REPLACE_UNUSED_INSTALLER:-false}" == true ]]; then
  python3 scripts/asc.py clear-unused-installer
fi
: "${MAC_INSTALLER_PRIVATE_KEY:?Missing CI Mac installer key}"
printf '%s' "$MAC_INSTALLER_PRIVATE_KEY" > "$work/installer.key"
unset MAC_INSTALLER_PRIVATE_KEY
openssl req -new -subj '/CN=eNet Remote CI Installer' \
  -key "$work/installer.key" -out "$work/installer.csr"
python3 scripts/asc.py issue-installer "$work"
openssl x509 -inform DER -in "$work/installer.cer" -out "$work/installer.pem"
installer_password="$(openssl rand -hex 32)"
openssl pkcs12 -export -legacy -inkey "$work/installer.key" -in "$work/installer.pem" \
  -out "$work/installer.p12" -passout "pass:$installer_password"
security import "$work/installer.p12" -P "$installer_password" -A -k "$SIGNING_KEYCHAIN_PATH"
security set-key-partition-list -S apple-tool:,apple: -s -k "$SIGNING_KEYCHAIN_PASSWORD" "$SIGNING_KEYCHAIN_PATH" >/dev/null

umask 022
installer_name="$(openssl x509 -in "$work/installer.pem" -noout -subject -nameopt sep_multiline |
  sed -n 's/^[[:space:]]*CN=//p')"
: "${installer_name:?Missing installer certificate common name}"
productbuild --component "$app" /Applications --sign "$installer_name" \
  --keychain "$SIGNING_KEYCHAIN_PATH" "$work/eNetRemote.pkg"
pkgutil --check-signature "$work/eNetRemote.pkg"

export API_PRIVATE_KEYS_DIR="$work"
install -m 600 "$ASC_KEY_PATH" "$work/AuthKey_${ASC_KEY_ID}.p8"
xcrun altool --upload-package "$work/eNetRemote.pkg" --apple-id "$app_id" \
  --api-key "$ASC_KEY_ID" --api-issuer "$ASC_ISSUER_ID"
python3 scripts/asc.py wait --version "$version" --build "$BUILD_NUMBER" --platform MAC_OS
