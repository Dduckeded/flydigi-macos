# Slim Wine prune

`Installer/prune-wine.sh` removes Wine pieces that the 64-bit `xHaptics Engine.exe` does not load. Each path below was deleted from a copy of the installed tree and then re-checked: the engine still answered `HTTP 200` on `/api/engine/version`, and the CoreAudio loopback path still logged `capture create=00000000` / `capture start=00000000`.

## Removed

- `share/wine/mono` — engine never loads `mscoree` or any .NET runtime.
- `share/wine/gecko` — engine never loads `mshtml` / `ieframe`.
- `lib/wine/i386-windows` — engine is PE32+ x86-64 and loads no 32-bit modules.
- `lib/gstreamer-1.0` and `lib/libgst*.dylib` — no GStreamer plugin is loaded.
- `lib/libx265.215.dylib`, `libavcodec.61.dylib`, `libavformat.61.dylib`, `libavfilter.10.dylib`, `libaom.3.dylib`, `libSvtAv1Enc.2.dylib`, `librsvg-2.2.dylib`, `libOpenEXR-3_2.31.dylib` — unused codec / SVG libraries.
- `share/man` — man pages only.

## Kept

- `share/wine/nls` — required. Without it `wineserver` exits with `failed to load l_intl.nls`.
- `lib/wine/x86_64-unix/winecoreaudio.so` and `coreaudio-original.so` — custom CoreAudio Process Tap loopback.
- The rest of `lib/wine/x86_64-windows` and `lib/wine/x86_64-unix`. Individual unused DLLs were left in place: this prefix already contains copies under `drive_c/windows/system32`, so deleting them from the Wine root would not prove a fresh prefix still boots.
