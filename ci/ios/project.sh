#!/usr/bin/env bash
# On GitHub's Macs: picks the newest Xcode 26 and makes ios/Leer.xcodeproj. (Homebrew takes far too long on the Intel ones.)
set -euo pipefail
cd "$(dirname "$0")/../../ios"
sudo xcode-select -s "$(ls -d /Applications/Xcode_26*.app | grep -viE 'beta|rc' | sort -V | tail -1)"
xcodebuild -version
curl -fsSL -o "$RUNNER_TEMP/xcodegen.zip" https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip
echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  $RUNNER_TEMP/xcodegen.zip" | shasum -a 256 -c -
unzip -q "$RUNNER_TEMP/xcodegen.zip" -d "$RUNNER_TEMP"
"$RUNNER_TEMP/xcodegen/bin/xcodegen"
