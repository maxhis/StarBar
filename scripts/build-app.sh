#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
config="${1:-release}"
swift build -c "$config"
bin="$(swift build -c "$config" --show-bin-path)"
app="$PWD/.build/StarBar.app"
iconInfo="$PWD/.build/StarBar-icon.plist"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun xcstringstool compile "$PWD/Resources/Localizable.xcstrings" \
    --output-directory "$app/Contents/Resources"
xcrun actool "$PWD/Resources/StarBar.icon" \
    --compile "$app/Contents/Resources" --app-icon StarBar \
    --platform macosx --target-device mac \
    --minimum-deployment-target "$(plutil -extract LSMinimumSystemVersion raw Info.plist)" \
    --output-partial-info-plist "$iconInfo" --output-format human-readable-text --warnings --errors
install -m 755 "$bin/StarBar" "$app/Contents/MacOS/StarBar"
cp Info.plist "$app/Contents/"
/usr/libexec/PlistBuddy -c "Merge '$iconInfo'" "$app/Contents/Info.plist"
codesign --force --sign - "$app"
touch "$app"
echo "$app"
