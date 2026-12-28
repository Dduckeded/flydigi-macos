#!/bin/zsh
set -eu
setopt nullglob

SUPPORT="$HOME/Library/Application Support/FlydigiMac"
PAYLOAD="${FLYDIGI_PAYLOAD:-${0:A:h}/payload}"
LOG="$SUPPORT/install.log"
NONINTERACTIVE="${FLYDIGI_INSTALL_NONINTERACTIVE:-0}"
SKIP_OJD="${FLYDIGI_SKIP_OJD:-0}"
APP_DIR="${FLYDIGI_APP_DIR:-/Applications}"
LAUNCH_AFTER="${FLYDIGI_LAUNCH_AFTER:-}"
OPEN_OJD_SETTINGS="${FLYDIGI_OPEN_OJD_SETTINGS:-}"
KEEP_ENGINE_SETUP="${FLYDIGI_KEEP_ENGINE_SETUP:-1}"
PRUNE_WINE="${FLYDIGI_PRUNE_WINE:-1}"
BUNDLED_WINE="${FLYDIGI_BUNDLED_WINE:-}"
BUNDLED_OJD="${FLYDIGI_BUNDLED_OJD:-}"
WINE_URLS=(
  "https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.20/wine-staging-11.20-macos-x64.tar.xz"
  "https://github.com/Gcenx/macOS_Wine_builds/releases/download/11.18/wine-staging-11.18-macos-x64.tar.xz"
)
OJD_DMG="https://gitlab.com/api/v4/projects/xte%2Fopenjoystickdriver%2FOpenJoystickDriver/packages/generic/OpenJoystickDriver/0.8.0/OpenJoystickDriver-0.8.0-macOS.dmg"

mkdir -p "$SUPPORT"
exec > >(tee -a "$LOG") 2>&1

say() { print -r -- "$1"; }
fail() { print -r -- "安装失败：$1"; exit 1; }

ask() {
  local prompt="$1"
  if [[ "$NONINTERACTIVE" == 1 ]]; then return 0; fi
  osascript -e "display dialog \"$prompt\" buttons {\"取消\", \"继续\"} default button \"继续\"" >/dev/null
}

note() {
  if [[ "$NONINTERACTIVE" == 1 ]]; then say "$1"; return; fi
  osascript -e "display dialog \"$1\" buttons {\"好\"} default button \"好\"" >/dev/null
}

need_cmd() { command -v "$1" >/dev/null || fail "缺少 $1"; }

find_engine_setup() {
  local hit
  for hit in "$HOME/Downloads"/Flydigi*.exe "$HOME/Downloads"/*Engine*.exe "$HOME/Downloads"/*飞智*.exe; do
    [[ -f "$hit" ]] && { print -r -- "$hit"; return 0; }
  done
  return 1
}

find_existing_prefix() {
  local bottle exe
  for bottle in "$HOME/Library/Containers/com.franke.Whisky/Bottles"/*(N/); do
    exe="$bottle/drive_c/Program Files/Flydigi/Engine/xHaptics Engine.exe"
    [[ -f "$exe" ]] && { print -r -- "$bottle"; return 0; }
  done
  [[ -f "$SUPPORT/prefix/drive_c/Program Files/Flydigi/Engine/xHaptics Engine.exe" ]] && { print -r -- "$SUPPORT/prefix"; return 0; }
  return 1
}

find_existing_wine() {
  local candidate
  for candidate in \
    "$SUPPORT/Wine" \
    "$HOME/Documents/FlydigiLoopback/Wine" \
    "$HOME/Library/Application Support/com.franke.Whisky/Libraries/Wine" \
    "/Applications/Wine Staging.app/Contents/Resources/wine" \
    "/Applications/Wine Devel.app/Contents/Resources/wine" \
    "/Applications/Wine Stable.app/Contents/Resources/wine"; do
    if check_wine "$candidate" >/dev/null 2>&1; then
      print -r -- "$candidate"
      return 0
    fi
  done
  return 1
}

check_wine() {
  [[ -x "$1/bin/wine" && -x "$1/bin/wineserver" ]] || return 1
  /bin/zsh "$PAYLOAD/prune-wine.sh" "$1" --check
}

install_rosetta() {
  [[ "$(uname -m)" == arm64 ]] || return 0
  if arch -x86_64 /usr/bin/true >/dev/null 2>&1; then
    say "Rosetta 已可用"
    return 0
  fi
  say "正在安装 Rosetta"
  softwareupdate --install-rosetta --agree-to-license || fail "Rosetta 安装失败"
}

prepare_wine() {
  local source="$1"
  local skip_prune="${2:-0}"
  local dest="$SUPPORT/Wine"
  check_wine "$source" || fail "Wine 运行环境不完整"
  if [[ "$source" != "$dest" ]]; then
    say "正在准备 Wine 运行环境"
    rm -rf "$dest"
    mkdir -p "$dest"
    cp -cR "$source/." "$dest/"
  fi
  local unix="$dest/lib/wine/x86_64-unix"
  [[ -f "$unix/winecoreaudio.so" ]] || fail "Wine 缺少音频模块"
  if [[ ! -f "$unix/coreaudio-original.so" ]]; then
    mv "$unix/winecoreaudio.so" "$unix/coreaudio-original.so"
  fi
  cp "$PAYLOAD/winecoreaudio.so" "$unix/winecoreaudio.so"
  codesign -s - -f "$unix/winecoreaudio.so" >/dev/null
  if [[ "$skip_prune" == 1 ]]; then
    say "已使用随安装包提供的精简 Wine，跳过再次精简"
  elif [[ "$PRUNE_WINE" == 1 ]]; then
    local support_wine="${SUPPORT}/Wine"
    support_wine="${support_wine:A}"
    if [[ "${dest:A}" == "$support_wine" ]]; then
      local prune_script="$PAYLOAD/prune-wine.sh"
      if [[ -x "$prune_script" ]]; then
        local prune_log=""
        if prune_log="$("$prune_script" "$dest" 2>&1)"; then
          [[ -n "$prune_log" ]] && say "$prune_log"
        else
          say "警告：Wine 精简失败，将继续使用完整 Wine"
          [[ -n "$prune_log" ]] && say "$prune_log"
        fi
      else
        say "警告：未找到 prune-wine.sh，跳过 Wine 精简"
      fi
    fi
  fi
  check_wine "$dest" || fail "复制后 Wine 运行环境不完整"
}

download_wine() {
  local url archive tmp app
  need_cmd curl
  tmp=$(mktemp -d "$SUPPORT/wine-download.XXXXXX")
  for url in $WINE_URLS; do
    say "正在下载 Wine：$url" >&2
    archive="$tmp/wine.tar.xz"
    if curl -fL --retry 3 -o "$archive" "$url"; then
      tar -xJf "$archive" -C "$tmp"
      app=$(print -l "$tmp"/Wine*.app(N/) | head -n 1)
      if [[ -n "$app" ]] && check_wine "$app/Contents/Resources/wine" >&2; then
        print -r -- "$app/Contents/Resources/wine"
        return 0
      fi
      if check_wine "$tmp/wine" >&2; then
        print -r -- "$tmp/wine"
        return 0
      fi
    fi
  done
  fail "无法下载完整的 Wine" >&2
}

unpack_bundled_wine() {
  local archive="$1"
  local dest="$SUPPORT/Wine"
  local tmp root nested backup
  tmp=$(mktemp -d "$SUPPORT/wine-bundled.XXXXXX") || return 1
  if ! tar -xJf "$archive" -C "$tmp"; then
    rm -rf "$tmp"
    return 1
  fi
  root="$tmp"
  if [[ ! -x "$root/bin/wine" ]]; then
    nested=$(print -l "$tmp"/Wine*.app/Contents/Resources/wine(N/) "$tmp"/wine(N/) | head -n 1)
    [[ -n "$nested" ]] && root="$nested"
  fi
  if ! check_wine "$root"; then
    rm -rf "$tmp"
    return 1
  fi
  # Stage and validate before replacing the previous runtime. The prefix is
  # separate and stays in place during an upgrade.
  backup=$(mktemp -d "$SUPPORT/wine-backup.XXXXXX") || { rm -rf "$tmp"; return 1; }
  if [[ -e "$dest" || -L "$dest" ]] && ! mv "$dest" "$backup/Wine"; then
    rm -rf "$tmp" "$backup"
    return 1
  fi
  if ! mv "$root" "$dest"; then
    if [[ -e "$backup/Wine" || -L "$backup/Wine" ]]; then
      mv "$backup/Wine" "$dest" || { say "原 Wine 环境保存在：$backup/Wine"; return 1; }
    fi
    rm -rf "$tmp" "$backup"
    return 1
  fi
  [[ "$root" == "$tmp" ]] || rm -rf "$tmp"
  rm -rf "$backup"
  return 0
}

install_engine() {
  local prefix="$1" wine_root="$2" setup="$3"
  local exe="$prefix/drive_c/Program Files/Flydigi/Engine/xHaptics Engine.exe"
  [[ -f "$exe" ]] && { say "已找到飞智引擎"; return 0; }
  [[ -n "$setup" && -f "$setup" ]] || fail "没有找到飞智官方引擎安装包"
  say "正在安装飞智官方引擎"
  export WINEPREFIX="$prefix"
  export PATH="$wine_root/bin:$PATH"
  export DYLD_FALLBACK_LIBRARY_PATH="$wine_root/lib"
  export WINEDEBUG="${WINEDEBUG:-fixme-all}"
  # Prefix creation needs neither the optional Mono/Gecko add-ons nor desktop shortcuts.
  # Scope these overrides to wineboot so the vendor installer retains normal DLL loading.
  WINEDLLOVERRIDES="mscoree,mshtml,winemenubuilder.exe=d" \
    "$wine_root/bin/wine" wineboot -u >/dev/null || fail "Wine 初始化失败"
  # Inno Setup uses /VERYSILENT. The NSIS /S switch can leave a wizard open.
  "$wine_root/bin/wine" "$setup" /VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- \
    || fail "飞智官方引擎安装程序运行失败"
  local waited=0
  while [[ ! -f "$exe" && $waited -lt 180 ]]; do
    sleep 2
    waited=$((waited + 2))
  done
  [[ -f "$exe" ]] || fail "飞智引擎没有安装成功"
}

install_bundled_ojd() {
  local archive="$1"
  local tmp app
  tmp=$(mktemp -d "$SUPPORT/ojd-bundled.XXXXXX") || return 1
  if ! tar -xJf "$archive" -C "$tmp"; then
    rm -rf "$tmp"
    return 1
  fi
  app=""
  if [[ -d "$tmp/OpenJoystickDriver.app" ]]; then
    app="$tmp/OpenJoystickDriver.app"
  else
    app=$(print -l "$tmp"/**/OpenJoystickDriver.app(N/) | head -n 1)
  fi
  if [[ -z "$app" || ! -d "$app" ]]; then
    rm -rf "$tmp"
    return 1
  fi
  if ! cp -R "$app" /Applications/OpenJoystickDriver.app; then
    rm -rf "$tmp"
    return 1
  fi
  rm -rf "$tmp"
  return 0
}

install_ojd() {
  if [[ -d /Applications/OpenJoystickDriver.app ]]; then
    say "OpenJoystickDriver 已安装"
    return 0
  fi
  say "正在安装 OpenJoystickDriver"
  if [[ -n "$BUNDLED_OJD" && -f "$BUNDLED_OJD" ]]; then
    if install_bundled_ojd "$BUNDLED_OJD"; then
      say "已从安装包安装 OpenJoystickDriver"
      return 0
    fi
    say "安装包内的 OpenJoystickDriver 无法解开，改为下载"
  fi
  local tmp dmg mount
  tmp=$(mktemp -d "$SUPPORT/ojd.XXXXXX")
  dmg="$tmp/ojd.dmg"
  if ! curl -fL --retry 3 -o "$dmg" "$OJD_DMG"; then
    say "OpenJoystickDriver 下载失败，请稍后从 https://openjoystickdriver.net/download/ 安装"
    return 0
  fi
  mount="$tmp/mount"
  mkdir -p "$mount"
  hdiutil attach "$dmg" -nobrowse -mountpoint "$mount" >/dev/null
  cp -R "$mount/OpenJoystickDriver.app" /Applications/OpenJoystickDriver.app
  hdiutil detach "$mount" >/dev/null || true
}

write_config() {
  local wine_root="$1" prefix="$2"
  mkdir -p "$SUPPORT"
  cat > "$SUPPORT/config.json" <<EOF
{
  "support": "$SUPPORT",
  "wineRoot": "$wine_root",
  "prefix": "$prefix",
  "bridge": "$SUPPORT/xinput-bridge"
}
EOF
}

say "开始安装飞智驱动"
[[ "$(uname -s)" == Darwin ]] || fail "只能在 macOS 上安装"
[[ -d "$APP_DIR" ]] || fail "安装位置不存在或不是文件夹：$APP_DIR"
[[ -w "$APP_DIR" ]] || fail "安装位置不可写：$APP_DIR"
for component in prune-wine.sh winecoreaudio.so xinput-bridge xinput1_4.dll; do
  [[ -s "$PAYLOAD/$component" ]] || fail "安装包缺少 $component，请检查下载是否完整或查看安全软件的隔离记录"
done
ask "安装程序会检查并补齐 Rosetta、Wine、飞智引擎和 OpenJoystickDriver。已经装过的部分会直接复用。"

install_rosetta

wine_source=""
bundled_wine_used=0
if [[ -n "$BUNDLED_WINE" ]]; then
  say "正在从安装包解开 Wine"
  unpack_bundled_wine "$BUNDLED_WINE" || fail "内置 Wine 无法解开或不完整，请检查下载是否完整或查看安全软件的隔离记录"
  wine_source="$SUPPORT/Wine"
  bundled_wine_used=1
else
  wine_source=$(find_existing_wine || true)
fi
if [[ -z "${wine_source:-}" ]]; then
  wine_source=$(download_wine)
fi
prepare_wine "$wine_source" "$bundled_wine_used"
wine_root="$SUPPORT/Wine"

prefix=""
setup=""
if [[ -n "${FLYDIGI_ENGINE_FOLDER:-}" && -f "$FLYDIGI_ENGINE_FOLDER/xHaptics Engine.exe" ]]; then
  case "$FLYDIGI_ENGINE_FOLDER" in
    */drive_c/Program\ Files/Flydigi/Engine)
      prefix="${FLYDIGI_ENGINE_FOLDER%/drive_c/Program Files/Flydigi/Engine}"
      ;;
  esac
  if [[ -z "$prefix" ]]; then
    prefix="$SUPPORT/prefix"
    mkdir -p "$prefix/drive_c/Program Files/Flydigi"
    rm -rf "$prefix/drive_c/Program Files/Flydigi/Engine"
    cp -R "$FLYDIGI_ENGINE_FOLDER" "$prefix/drive_c/Program Files/Flydigi/Engine"
  fi
  say "已使用所选的飞智引擎"
else
  prefix=$(find_existing_prefix || true)
fi
if [[ -z "${prefix:-}" ]]; then
  prefix="$SUPPORT/prefix"
  mkdir -p "$prefix"
  setup="${FLYDIGI_ENGINE_SETUP:-}"
  if [[ -z "$setup" ]]; then
    setup=$(find_engine_setup || true)
  fi
  if [[ -z "${setup:-}" && "$NONINTERACTIVE" != 1 ]]; then
    setup=$(osascript -e 'POSIX path of (choose file with prompt "请选择飞智官方引擎安装包")') || fail "未选择飞智引擎安装包"
  fi
  install_engine "$prefix" "$wine_root" "$setup"
elif [[ ! -f "$prefix/drive_c/Program Files/Flydigi/Engine/xHaptics Engine.exe" ]]; then
  fail "所选位置没有飞智引擎"
else
  say "复用已有的飞智引擎环境"
fi

mkdir -p "$SUPPORT"
cp "$PAYLOAD/xinput-bridge" "$SUPPORT/xinput-bridge"
chmod +x "$SUPPORT/xinput-bridge"
cp "$PAYLOAD/xinput1_4.dll" "$prefix/drive_c/Program Files/Flydigi/Engine/xinput1_4.dll"

if [[ "$SKIP_OJD" == 1 ]]; then
  say "已跳过 OpenJoystickDriver"
else
  install_ojd
fi

rm -rf "$APP_DIR/飞智空间站.app"
cp -R "$PAYLOAD/飞智空间站.app" "$APP_DIR/飞智空间站.app"
write_config "$wine_root" "$prefix"

if [[ "$KEEP_ENGINE_SETUP" == 0 ]]; then
  if [[ -n "${FLYDIGI_ENGINE_SETUP:-}" && "$FLYDIGI_ENGINE_SETUP" == "$SUPPORT/incoming/"* ]]; then
    rm -f "$FLYDIGI_ENGINE_SETUP"
  fi
fi

say "安装完成"
note "安装完成。请打开飞智空间站。第一次使用时，如系统询问，请允许系统音频录制，并在 OpenJoystickDriver 里允许输入监控和驱动扩展。"

should_launch_station=0
should_open_ojd=0
if [[ -n "$LAUNCH_AFTER" ]]; then
  [[ "$LAUNCH_AFTER" != 0 ]] && should_launch_station=1
elif [[ "$NONINTERACTIVE" != 1 ]]; then
  should_launch_station=1
fi
if [[ -n "$OPEN_OJD_SETTINGS" ]]; then
  [[ "$OPEN_OJD_SETTINGS" != 0 ]] && should_open_ojd=1
elif [[ "$NONINTERACTIVE" != 1 ]]; then
  should_open_ojd=1
fi
if [[ "$SKIP_OJD" == 1 ]]; then
  should_open_ojd=0
fi
if [[ "$should_launch_station" == 1 ]]; then
  open -a "$APP_DIR/飞智空间站.app" || true
fi
if [[ "$should_open_ojd" == 1 ]]; then
  open -a "/Applications/OpenJoystickDriver.app" || true
fi
