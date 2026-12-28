#!/bin/zsh
set -eu
root="${0:A:h:h}"
out="$root/dist/飞智驱动安装.app"
payload="$out/Contents/Resources/payload"
rm -rf "$out"
mkdir -p "$out/Contents/MacOS" "$payload"

# Build the station into the payload, then copy it to Applications during install.
stage=$(mktemp -d)
swiftc -parse-as-library -O \
  -target arm64-apple-macosx14.0 \
  -framework SwiftUI -framework AppKit \
  "$root/MacSpaceStation/MacSpaceStationApp.swift" \
  "$root/MacSpaceStation/ContentView.swift" \
  "$root/MacSpaceStation/StationModel.swift" \
  "$root/MacSpaceStation/HapticConfig.swift" \
  "$root/MacSpaceStation/EngineClient.swift" \
  -o "$stage/MacSpaceStation"
mkdir -p "$payload/飞智空间站.app/Contents/MacOS" "$payload/飞智空间站.app/Contents/Resources"
cp "$root/MacSpaceStation/Info.plist" "$payload/飞智空间站.app/Contents/Info.plist"
cp "$root/MacSpaceStation/AppIcon.icns" "$payload/飞智空间站.app/Contents/Resources/AppIcon.icns"
cp "$stage/MacSpaceStation" "$payload/飞智空间站.app/Contents/MacOS/MacSpaceStation"
codesign -s - -f "$payload/飞智空间站.app"

clang -arch arm64 -mmacosx-version-min=14.2 -fobjc-arc -O2 -Wall -framework Foundation -framework IOKit -framework IOUSBHost \
  "$root/xinput-bridge.m" -o "$payload/xinput-bridge"
x86_64-w64-mingw32-gcc -shared -O2 -Wall "$root/xinput1_4.c" "$root/xinput1_4.def" -o "$payload/xinput1_4.dll"
clang -arch x86_64 -mmacosx-version-min=14.2 -dynamiclib -O2 -Wall -fobjc-arc \
  -framework Foundation -framework CoreAudio -install_name @rpath/fd-loopback.so \
  -Wl,-rpath,@loader_path "$root/bridge.m" -o "$payload/winecoreaudio.so"
codesign -s - -f "$payload/winecoreaudio.so"
cp "$root/Installer/prune-wine.sh" "$payload/prune-wine.sh"
chmod +x "$payload/prune-wine.sh"

cp "$root/Installer/install.zsh" "$out/Contents/Resources/install.zsh"
chmod +x "$out/Contents/Resources/install.zsh"
swiftc -parse-as-library -O \
  -target arm64-apple-macosx14.0 \
  -framework SwiftUI -framework AppKit \
  "$root/Installer/InstallerApp.swift" \
  -o "$out/Contents/MacOS/飞智驱动安装"
cat > "$out/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>飞智驱动安装</string>
  <key>CFBundleIdentifier</key>
  <string>local.flydigi.installer</string>
  <key>CFBundleName</key>
  <string>飞智驱动安装</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.3</string>
  <key>CFBundleVersion</key>
  <string>4</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.2</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
EOF
codesign -s - -f "$out"
rm -rf "$stage"
print "$out"
