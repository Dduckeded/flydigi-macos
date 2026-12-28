# Slim Wine prune

`Installer/prune-wine.sh` removes the optional bundled Wine Mono and Gecko runtimes and man pages. It retains Wine's Windows DLLs and native runtime libraries, including GStreamer.

The official Flydigi installer can be 32-bit even though the engine is 64-bit. `lib/wine/i386-windows` is needed to populate `syswow64` in a new prefix; without it, setup can fail to load `ntdll.dll` (`c0000135`). `share/wine/nls` is also required for Wine initialization.

The offline builder starts from the pinned [Wine Staging 11.20 macOS release](https://github.com/Gcenx/macOS_Wine_builds/releases/tag/11.20), not from an existing Wine installation. Set `FLYDIGI_WINE_ARCHIVE` to reuse a local copy of that exact archive; the builder verifies its SHA-256 either way.

For release validation, initialize a new `WINEPREFIX` with the packaged Wine and run both `system32\cmd.exe` and `syswow64\cmd.exe`. An existing prefix may already have the DLLs and hide an incomplete archive.
