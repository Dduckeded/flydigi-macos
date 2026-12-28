#!/bin/zsh
set -eu

root="${1:?Usage: prune-wine.sh /absolute/path/to/Wine}"
[[ "$root" == /* ]] || { print -u2 -- "Wine root must be absolute"; exit 1; }
root="${root:A}"
[[ "$root" != / ]] || exit 1

# The engine is 64-bit, but the vendor's installer is 32-bit. Keep WoW64
# and all native runtime libraries, including GStreamer and FFmpeg.
required=(
  bin/wine
  bin/wineserver
  lib/wine/x86_64-unix/winecoreaudio.so
  lib/wine/x86_64-windows/ntdll.dll
  lib/wine/i386-windows/ntdll.dll
  lib/wine/i386-windows/kernel32.dll
  lib/wine/i386-windows/shfolder.dll
  lib/wine/i386-windows/cmd.exe
  share/wine/nls/l_intl.nls
)
for rel in "${required[@]}"; do
  [[ -s "$root/$rel" ]] || { print -u2 -- "Wine is incomplete: $rel"; exit 1; }
done

[[ "${2:-}" != --check ]] || exit 0

# Only omit optional add-ons and documentation, not DLLs or plugins.
for rel in share/wine/mono share/wine/gecko share/man; do
  target="$root/$rel"
  [[ "${target:A}" == "$root/"* ]] || { print -u2 -- "Path escapes Wine root: $rel"; exit 1; }
  if [[ -e "$target" || -L "$target" ]]; then
    rm -rf -- "$target"
    print -r -- "Removed optional $rel"
  fi
done
