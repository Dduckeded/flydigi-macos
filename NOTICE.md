# Third-party notices

This repository contains original interoperability code, installer scripts, and
documentation for running Flydigi haptic gamepads on Apple Silicon Macs. Several
components used at install time or runtime are owned by other parties. Those
components keep their own licenses.

## OpenJoystickDriver

OpenJoystickDriver is a separate open-source project maintained by another
developer. It is an optional component. It is not part of Flydigi's software,
and it is not part of this repository's source tree.

- Website: https://openjoystickdriver.net/
- Source: https://gitlab.com/xte/openjoystickdriver/OpenJoystickDriver
- Current license: MIT OR Apache-2.0, at the recipient's option
- Older releases up to 0.6.2: MPL-2.0

The online installer (`飞智驱动安装.app`) can download OpenJoystickDriver at
install time. The offline installer (`飞智驱动安装-离线版.app`) may bundle a
copy of the application. In both cases the OpenJoystickDriver license files
that ship with that application remain the governing terms for that software.

OpenJoystickDriver provides a virtual controller so that macOS games and the
Game Controller framework can recognise the pad. Haptic output still depends
on the Flydigi engine and the loopback path documented in this repository.

## Wine

Wine is licensed under the GNU Lesser General Public License, version 2.1 or
later (LGPL-2.1+).

This repository does not redistribute Wine in source form. The installer
downloads a third-party macOS Wine build from Gcenx/macOS_Wine_builds:

https://github.com/Gcenx/macOS_Wine_builds

The v1.0.3 offline installer bundles a pruned copy of Wine Staging 11.20:

- Binary release and macOS build patches: https://github.com/Gcenx/macOS_Wine_builds/releases/tag/11.20
- Wine source and license: https://github.com/wine-mirror/wine/tree/wine-11.20
- Wine Staging patches: https://github.com/wine-staging/wine-staging/tree/v11.20

The patched `winecoreaudio.so` in this project is original code that loads the
stock CoreAudio backend as `coreaudio-original.so`. The stock Wine module
remains Wine's software.

## Flydigi xHaptics Engine and Space Station

`xHaptics Engine.exe`, Flydigi Space Station, and related Flydigi firmware,
drivers, and assets are proprietary software owned by Flydigi.

Those binaries are **not included** in this repository and are **not
redistributed** by this project. Users must obtain the official engine from
Flydigi themselves, for example from:

https://space_station.flydigi.com/

The SwiftUI application `飞智空间站` in `MacSpaceStation/` is an independent
control panel that talks to the engine's local HTTP API. It is not Flydigi
Space Station.

## Unofficial interoperability project

This project is unofficial. It is not affiliated with, endorsed by, or
sponsored by Flydigi. It is an interoperability effort that lets hardware the
user already owns run a vendor-supplied Windows engine on Apple Silicon Macs.

Flydigi, APEX, Space Station, and related names are trademarks of their
respective owners. Use of those names here is descriptive.

Wine is a trademark of WineHQ. OpenJoystickDriver is a project of its own
maintainer. Creative Commons, Apple, macOS, and related names belong to their
respective owners.
