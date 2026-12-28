#!/bin/zsh
set -eu
setopt nullglob pipefail

root="${0:A:h:h}"
small_app="$root/dist/飞智驱动安装.app"
out="$root/dist/飞智驱动安装-离线版.app"
payload="$out/Contents/Resources/payload"
resources="$out/Contents/Resources"
ojd_app="/Applications/OpenJoystickDriver.app"
# URL recorded in Installer/install.zsh. GitLab currently serves 0.8.0 under the
# package name OpenJoystickDriver, so the working package URL is tried next.
OJD_DMG="$(sed -n 's/^OJD_DMG="\(.*\)"/\1/p' "$root/Installer/install.zsh" | head -n 1)"
OJD_DMG_PACKAGE="https://gitlab.com/api/v4/projects/xte%2Fopenjoystickdriver%2FOpenJoystickDriver/packages/generic/OpenJoystickDriver/0.8.0/OpenJoystickDriver-0.8.0-macOS.dmg"
if [[ -z "$OJD_DMG" ]]; then
  OJD_DMG="https://gitlab.com/api/v4/projects/xte%2Fopenjoystickdriver%2FOpenJoystickDriver/packages/generic/release/0.8.0/OpenJoystickDriver-0.8.0-macOS.dmg"
fi
WINE_URL="https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.20/wine-staging-11.20-macos-x64.tar.xz"
WINE_SHA256="4df858c5e72920deaf123cbc29fa2b9e64c23bcf2dea59e0a7047b879b9cd952"

stage=""
station_stage=""
ojd_mount=""

cleanup() {
  if [[ -n "${ojd_mount:-}" && -d "$ojd_mount" ]]; then
    hdiutil detach "$ojd_mount" >/dev/null 2>&1 || true
  fi
  [[ -n "${station_stage:-}" ]] && rm -rf "$station_stage"
  [[ -n "${stage:-}" ]] && rm -rf "$stage"
}
trap cleanup EXIT INT TERM

if [[ -d "$small_app" ]]; then
  print -r -- "Keeping existing small installer: $small_app"
fi

stage=$(mktemp -d "${TMPDIR:-/tmp}/flydigi-offline.XXXXXX")
station_stage=$(mktemp -d "${TMPDIR:-/tmp}/flydigi-station.XXXXXX")
wine_stage="$stage/wine"
ojd_stage="$stage/ojd"
license_stage="$stage/licenses"
mkdir -p "$wine_stage" "$ojd_stage" "$license_stage"

obtain_wine() {
  local archive app extracted
  archive="${FLYDIGI_WINE_ARCHIVE:-$stage/wine-download.tar.xz}"
  if [[ -z "${FLYDIGI_WINE_ARCHIVE:-}" ]]; then
    print -r -- "Downloading Wine: $WINE_URL"
    curl -fL --retry 3 -o "$archive" "$WINE_URL"
  fi
  print -r -- "$WINE_SHA256  $archive" | shasum -a 256 -c -
  mkdir "$stage/wine-download"
  tar -xJf "$archive" -C "$stage/wine-download"
  app=$(print -l "$stage/wine-download"/Wine*.app(N/) | head -n 1)
  extracted="$stage/wine-download/wine"
  if [[ -n "$app" && -x "$app/Contents/Resources/wine/bin/wine" ]]; then
    extracted="$app/Contents/Resources/wine"
  fi
  [[ -x "$extracted/bin/wine" ]] || { print -u2 -- "Unexpected upstream Wine layout"; exit 1; }
  # Record the upstream inventory independently of the files that survived extraction.
  tar -tJf "$archive" | awk -v prefix="${extracted#"$stage/wine-download/"}"/ '
    { sub(/^\.\//, "") }
    index($0, prefix) == 1 {
      rel = substr($0, length(prefix) + 1)
      if (rel != "" && rel !~ /^(share\/wine\/(mono|gecko)|share\/man)(\/|$)/) print rel
    }
  ' | LC_ALL=C sort -u > "$stage/wine-expected.txt"
  [[ -s "$stage/wine-expected.txt" ]] || { print -u2 -- "Wine inventory is empty"; exit 1; }
  cp -cR "$extracted/." "$wine_stage/"
}

ojd_version_of() {
  local app="$1"
  defaults read "$app/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null \
    || defaults read "$app/Contents/Info" CFBundleShortVersionString 2>/dev/null \
    || print "unknown"
}

detach_ojd_mount() {
  if [[ -n "${ojd_mount:-}" ]]; then
    hdiutil detach "$ojd_mount" >/dev/null 2>&1 || true
    ojd_mount=""
  fi
}

download_ojd_dmg() {
  local dmg="$1" url
  for url in "$OJD_DMG" "$OJD_DMG_PACKAGE"; do
    [[ -n "$url" ]] || continue
    print -r -- "Downloading OpenJoystickDriver 0.8.0 DMG: $url"
    if curl -fL --retry 3 -o "$dmg" "$url"; then
      if [[ -s "$dmg" ]]; then
        return 0
      fi
    fi
    print -u2 -- "Download failed: $url"
    rm -f "$dmg"
  done
  return 1
}

obtain_ojd() {
  local dmg mount version fallback_version
  dmg="$stage/ojd.dmg"
  mount="$stage/ojd-mount"
  mkdir -p "$mount"

  if download_ojd_dmg "$dmg"; then
    ojd_mount="$mount"
    if hdiutil attach -nobrowse -mountpoint "$mount" "$dmg"; then
      if [[ -d "$mount/OpenJoystickDriver.app" ]]; then
        print -r -- "Copying OpenJoystickDriver.app from mounted 0.8.0 DMG"
        cp -cR "$mount/OpenJoystickDriver.app" "$ojd_stage/OpenJoystickDriver.app"
        detach_ojd_mount
      else
        print -u2 -- "Mounted DMG is missing OpenJoystickDriver.app"
        detach_ojd_mount
      fi
    else
      print -u2 -- "Failed to mount OpenJoystickDriver DMG"
      detach_ojd_mount
    fi
  fi

  if [[ ! -d "$ojd_stage/OpenJoystickDriver.app" ]]; then
    if [[ -d "$ojd_app" ]]; then
      fallback_version=$(ojd_version_of "$ojd_app")
      print -u2 -- "WARNING: OpenJoystickDriver 0.8.0 download/mount failed."
      print -u2 -- "WARNING: Falling back to locally installed $ojd_app"
      print -u2 -- "WARNING: Version actually used: $fallback_version"
      cp -cR "$ojd_app" "$ojd_stage/OpenJoystickDriver.app"
    else
      print -u2 -- "Unable to obtain OpenJoystickDriver 0.8.0 and no local app is installed"
      exit 1
    fi
  fi

  version=$(ojd_version_of "$ojd_stage/OpenJoystickDriver.app")
  print -r -- "OpenJoystickDriver CFBundleShortVersionString: $version"
}

copy_ojd_licenses() {
  local app="$ojd_stage/OpenJoystickDriver.app"
  local src dest base copied=0
  # Drop leftover 0.6.0 license names before copying what this bundle ships.
  rm -f "$resources"/OpenJoystickDriver-LICENSE \
    "$resources"/OpenJoystickDriver-LICENSE-MIT \
    "$resources"/OpenJoystickDriver-LICENSE-APACHE \
    "$resources"/OpenJoystickDriver-MPL-2.0.txt \
    "$resources"/OpenJoystickDriver-THIRD_PARTY_NOTICES.md \
    "$resources"/OpenJoystickDriver-ATTRIBUTION.txt \
    "$resources"/OpenJoystickDriver-COPYING*

  while IFS= read -r src; do
    [[ -f "$src" ]] || continue
    base="${src:t}"
    dest="$resources/OpenJoystickDriver-$base"
    print -r -- "Copying OJD license file: $src -> $dest"
    cp "$src" "$dest"
    copied=1
  done < <(find "$app" \( -iname 'LICENSE*' -o -iname 'COPYING*' -o -iname 'THIRD_PARTY_NOTICES*' \) -type f | sort)

  # The upstream app bundle ships no LICENSE file, so fetch the dual-license
  # texts from the project repository and write an accurate attribution note.
  local raw="https://gitlab.com/xte/openjoystickdriver/OpenJoystickDriver/-/raw/main"
  local fetched=0
  if curl -fsSL -m 20 -o "$resources/OpenJoystickDriver-LICENSE-MIT" "$raw/LICENSE-MIT" 2>/dev/null; then
    fetched=$((fetched + 1))
  fi
  if curl -fsSL -m 20 -o "$resources/OpenJoystickDriver-LICENSE-APACHE" "$raw/LICENSE-APACHE" 2>/dev/null; then
    fetched=$((fetched + 1))
  fi
  if [[ "$fetched" -eq 2 ]]; then
    copied=1
    print -r -- "Fetched OpenJoystickDriver MIT and Apache-2.0 license texts"
  else
    rm -f "$resources/OpenJoystickDriver-LICENSE-MIT" "$resources/OpenJoystickDriver-LICENSE-APACHE"
    print -u2 -- "WARNING: could not fetch OpenJoystickDriver license texts from the project repository"
  fi

  local version
  version=$(ojd_version_of "$app")
  cat > "$resources/OpenJoystickDriver-ATTRIBUTION.txt" <<EOF
OpenJoystickDriver $version
https://openjoystickdriver.net/
https://gitlab.com/xte/openjoystickdriver/OpenJoystickDriver

This offline installer redistributes OpenJoystickDriver $version.

OpenJoystickDriver is licensed under either of:

  - MIT License          (OpenJoystickDriver-LICENSE-MIT)
  - Apache License 2.0   (OpenJoystickDriver-LICENSE-APACHE)

at your option. The full texts of both licenses are included alongside this
file. The upstream application bundle does not ship a LICENSE file, so the
texts were obtained from the project repository listed above.

OpenJoystickDriver is a separate open-source project by another developer.
It is not part of Flydigi's software and is not affiliated with or endorsed
by Flydigi.

See OpenJoystickDriver-THIRD_PARTY_NOTICES.md for notices covering the
components bundled inside OpenJoystickDriver itself.
EOF
  copied=1

  if [[ "$copied" -eq 0 ]]; then
    print -u2 -- "WARNING: extracted OpenJoystickDriver.app shipped no LICENSE/COPYING/THIRD_PARTY_NOTICES files"
  fi
}

obtain_wine

unix="$wine_stage/lib/wine/x86_64-unix"
[[ -x "$wine_stage/bin/wine" ]] || { print -u2 -- "Staged Wine is missing bin/wine"; exit 1; }
[[ -f "$unix/winecoreaudio.so" ]] || { print -u2 -- "Staged Wine is missing winecoreaudio.so"; exit 1; }
if [[ ! -f "$unix/coreaudio-original.so" ]]; then
  # Fresh Wine trees only have the stock module; prune-wine.sh requires both files.
  cp "$unix/winecoreaudio.so" "$unix/coreaudio-original.so"
fi

print -r -- "Pruning staged Wine at $wine_stage"
/bin/zsh "$root/Installer/prune-wine.sh" "$wine_stage"

[[ -f "$unix/winecoreaudio.so" ]] || { print -u2 -- "winecoreaudio.so missing after prune"; exit 1; }
[[ -f "$unix/coreaudio-original.so" ]] || { print -u2 -- "coreaudio-original.so missing after prune"; exit 1; }
[[ -d "$wine_stage/share/wine/nls" ]] || { print -u2 -- "share/wine/nls missing after prune"; exit 1; }
print -r -- "Slim Wine size: $(du -sh "$wine_stage" | awk '{print $1}')"
print -r -- "winecoreaudio.so: $(ls -l "$unix/winecoreaudio.so")"
print -r -- "coreaudio-original.so: $(ls -l "$unix/coreaudio-original.so")"

print -r -- "Compressing slim Wine"
tar -cJf "$stage/wine-slim.tar.xz" -C "$wine_stage" .
tar -tJf "$stage/wine-slim.tar.xz" | awk 'sub(/^\.\//, "") && length($0)' \
  | LC_ALL=C sort -u > "$stage/wine-packaged.txt"
LC_ALL=C comm -23 "$stage/wine-expected.txt" "$stage/wine-packaged.txt" > "$stage/wine-missing.txt"
if [[ -s "$stage/wine-missing.txt" ]]; then
  print -u2 -- "Slim Wine is missing upstream files:"
  cat "$stage/wine-missing.txt" >&2
  exit 1
fi
print -r -- "wine-slim.tar.xz: $(du -sh "$stage/wine-slim.tar.xz" | awk '{print $1}')"

obtain_ojd
[[ -d "$ojd_stage/OpenJoystickDriver.app" ]] || { print -u2 -- "OpenJoystickDriver.app missing from staging"; exit 1; }
print -r -- "Compressing OpenJoystickDriver"
tar -cJf "$stage/ojd.tar.xz" -C "$ojd_stage" .
print -r -- "ojd.tar.xz: $(du -sh "$stage/ojd.tar.xz" | awk '{print $1}')"

rm -rf "$out"
mkdir -p "$out/Contents/MacOS" "$payload"

swiftc -parse-as-library -O \
  -target arm64-apple-macosx14.0 \
  -framework SwiftUI -framework AppKit \
  "$root/MacSpaceStation/MacSpaceStationApp.swift" \
  "$root/MacSpaceStation/ContentView.swift" \
  "$root/MacSpaceStation/StationModel.swift" \
  "$root/MacSpaceStation/HapticConfig.swift" \
  "$root/MacSpaceStation/EngineClient.swift" \
  -o "$station_stage/MacSpaceStation"
mkdir -p "$payload/飞智空间站.app/Contents/MacOS" "$payload/飞智空间站.app/Contents/Resources"
cp "$root/MacSpaceStation/Info.plist" "$payload/飞智空间站.app/Contents/Info.plist"
cp "$root/MacSpaceStation/AppIcon.icns" "$payload/飞智空间站.app/Contents/Resources/AppIcon.icns"
cp "$station_stage/MacSpaceStation" "$payload/飞智空间站.app/Contents/MacOS/MacSpaceStation"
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

cp "$root/Installer/install.zsh" "$resources/install.zsh"
chmod +x "$resources/install.zsh"
cp "$stage/wine-slim.tar.xz" "$resources/wine-slim.tar.xz"
cp "$stage/ojd.tar.xz" "$resources/ojd.tar.xz"
cp "$root/NOTICE.md" "$resources/THIRD_PARTY_NOTICES.md"
curl -fsSL --retry 3 -o "$resources/Wine-COPYING.LIB" \
  https://raw.githubusercontent.com/wine-mirror/wine/wine-11.20/COPYING.LIB

# License and attribution live in the installer bundle, not inside the tar.
copy_ojd_licenses
ojd_version=$(ojd_version_of "$ojd_stage/OpenJoystickDriver.app")
cat > "$resources/OpenJoystickDriver-ATTRIBUTION.txt" <<EOF
OpenJoystickDriver ${ojd_version}
https://openjoystickdriver.net/
https://gitlab.com/xte/openjoystickdriver/OpenJoystickDriver

This offline installer redistributes OpenJoystickDriver ${ojd_version}.
The project is open source. See the license files copied from the
OpenJoystickDriver ${ojd_version} application bundle.
EOF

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

print -r -- "$out"
du -sh "$out"
