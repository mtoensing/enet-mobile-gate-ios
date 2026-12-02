#!/bin/bash
set -euo pipefail
xcode_version="$(xcodebuild -version | awk '$1 == "Xcode" { print $2; exit }')"
sdk_version="$(xcrun --sdk iphoneos --show-sdk-version)"
if [[ "${xcode_version%%.*}" -lt 27 || "${sdk_version%%.*}" -lt 27 ]]; then
  echo "Xcode 27+ and the iOS 27+ SDK are required (Apple ITMS-90725). Selected: Xcode $xcode_version, iOS SDK $sdk_version." >&2
  exit 1
fi
printf 'Validated toolchain: Xcode %s, iOS SDK %s\n' "$xcode_version" "$sdk_version"
