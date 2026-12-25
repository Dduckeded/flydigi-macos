#!/bin/zsh
set -eu
cd "${0:A:h}"
app="/Applications/飞智空间站.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/Info.plist"
cp AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
swiftc -parse-as-library -O \
  -target arm64-apple-macosx14.0 \
  -framework SwiftUI -framework AppKit \
  MacSpaceStationApp.swift ContentView.swift StationModel.swift HapticConfig.swift EngineClient.swift \
  -o "$app/Contents/MacOS/MacSpaceStation"
codesign -s - -f "$app"
print "$app"
