#!/bin/bash
set -euo pipefail
scripts/check-xcode.sh
xcodebuild -project eNetRemote.xcodeproj -scheme 'eNet Remote' \
  -configuration Release -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "${DERIVED_DATA_PATH:-.build/xcode}" CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)" build
