# FlydigiLoopback

在 Apple Silicon Mac 上运行飞智触觉手柄的音频震动，包括飞智官方仅提供 Windows 版本的实时音频触觉。

## English summary

FlydigiLoopback is an unofficial macOS interoperability project. It runs the
vendor Windows driver `xHaptics Engine.exe` under Wine on Apple Silicon, feeds
system audio into that engine through a CoreAudio Process Tap, and replaces the
Windows-only Space Station UI with a native SwiftUI control panel. The official
Flydigi engine is proprietary and is not included; users must download it
themselves. Tested on the Flydigi APEX 6 (VID:PID `37d7:2502`). Licensed under
CC BY-NC 4.0. See `NOTICE.md` for third-party components.

## 这是什么

飞智手柄的实时音频触觉由 Windows 程序 `xHaptics Engine.exe` 提供。官方空间站与该引擎没有 macOS 版本，因此在 Mac 上无法直接使用这套音频驱动震动。

本项目的做法是：

- 用 Wine（x86_64，经 Rosetta 2）运行官方引擎。引擎在本机提供 HTTP API：`http://127.0.0.1:18757`。
- 用修补后的 Wine CoreAudio 后端 `winecoreaudio.so`（源文件 `bridge.m`）拦截 WASAPI loopback，改为通过 macOS CoreAudio Process Tap 采集系统正在播放的声音。
- 用原生 SwiftUI 应用「飞智空间站」（`MacSpaceStation/`）完成驱动启停、音频触觉设置、预设和实时同步。

官方引擎二进制不可再分发，本仓库不包含该文件。使用者需要自行从飞智官方渠道下载。

## 功能

- 在 Apple Silicon Mac 上启动和停止飞智触觉引擎
- 将系统音频送入引擎的实时音频触觉通路
- 在「飞智空间站」中调整握把 / 扳机模式、强度、预设、人声抑制和自动休眠
- 全局配置与按游戏配置
- 通过自定义 `xinput1_4.dll` 与 `xinput-bridge` 向引擎报告手柄活动，保持握把活动门控
- 可选安装 OpenJoystickDriver，使 macOS 游戏识别虚拟手柄
- 提供在线安装包与离线安装包两种安装程序
- 安装时精简 Wine，去掉引擎不加载的组件

## 系统要求

| 项目 | 要求 |
| --- | --- |
| 电脑 | Apple Silicon Mac |
| 系统 | macOS 14 或更高版本 |
| 转译 | Rosetta 2（引擎与 Wine 为 x86_64） |
| 手柄 | 已在 APEX 6 上测试（VID:PID `37d7:2502`） |
| 官方引擎 | **必须由使用者自行下载**。`xHaptics Engine.exe` 不可捆绑、不可再分发 |
| 系统权限 | 首次使用时可能需要允许「系统音频录制」。OpenJoystickDriver 需要「输入监控」和 DriverKit 扩展 |

官方下载页：https://space_station.flydigi.com/

## 安装

安装程序有两个变体。两者都**不会**内置飞智官方引擎，安装时都需要使用者提供官方 `.exe` 安装包，或已经安装好的引擎文件夹。

| 安装包 | 大约体积 | 是否需要网络 | 内置内容 |
| --- | --- | --- | --- |
| `飞智驱动安装.app` | 约 1.6M | 需要。安装时下载 Wine 与 OpenJoystickDriver | 安装向导、空间站、桥接程序、音频回环模块。Wine 下载后精简到约 469M |
| `飞智驱动安装-离线版.app` | 约 106M | 安装 Wine 与 OpenJoystickDriver 时不需要下载 | 预精简的 Wine、OpenJoystickDriver，以及与在线包相同的本项目组件 |

安装完成后，运行时文件位于 `~/Library/Application Support/FlydigiMac/`。配置文件为该目录下的 `config.json`。

### 安装向导（共 5 步）

1. **欢迎使用飞智驱动安装程序**  
   说明本程序会配置飞智触觉驱动，并使用官方引擎与 Wine 转译层。官方引擎无法随安装程序分发。

2. **选择飞智驱动**  
   打开官方下载页，下载引擎后，将 `.exe` 或已安装的引擎文件夹拖入窗口，或点击选择。若本机已经装过引擎，这一步可以跳过。

3. **OpenJoystickDriver**  
   可选择同时安装该独立开源项目。它提供虚拟手柄，使只读取标准 macOS 手柄接口的游戏能够识别设备。它不属于飞智软件。网站：https://openjoystickdriver.net/

4. **安装选项**  
   选择「飞智空间站」的安装位置（默认 `/Applications`），以及安装完成后是否启动空间站、是否打开 OpenJoystickDriver 设置、是否保留官方驱动安装包副本。

5. **安装摘要**  
   核对将要安装、更新或跳过的项目，然后开始安装。完成后打开「飞智空间站」。若系统询问，允许系统音频录制。若安装了 OpenJoystickDriver，还需授予输入监控并允许 DriverKit 扩展。

## 架构

| 组件 | 路径 | 作用 |
| --- | --- | --- |
| `xHaptics Engine.exe` | 由使用者提供，安装到 Wine 前缀 | 官方 Windows 引擎。DSP、HID 输出、本地 HTTP API |
| `winecoreaudio.so` | 由 `bridge.m` 编译 | 修补后的 Wine CoreAudio 后端。用 Process Tap 实现 WASAPI loopback，并拒绝麦克风采集 |
| `xinput-bridge` | 由 `xinput-bridge.m` 编译 | 原生 arm64 守护进程。读取虚拟手柄报告，写入 `flydigi-xinput.bin` |
| `xinput1_4.dll` | 由 `xinput1_4.c` 与 `xinput1_4.def` 编译 | 放入 Wine 前缀的 Win64 DLL。读取状态文件，保持引擎的握把活动门控 |
| 飞智空间站 | `MacSpaceStation/` | SwiftUI 控制面板。启停驱动，同步音频触觉设置 |
| 安装程序 | `Installer/` | 五页 SwiftUI 向导，以及 `install.zsh`、`prune-wine.sh`、构建脚本 |
| OpenJoystickDriver | 可选，第三方 | 创建虚拟手柄，供 macOS 游戏使用 |

音频与震动数据流：

```
系统音频
  -> CoreAudio Process Tap
  -> 修补后的 winecoreaudio.so
  -> WASAPI loopback
  -> xHaptics Engine
  -> 通过 HID 写入手柄
```

手柄输入数据流：

```
APEX 6
  -> OpenJoystickDriver 虚拟手柄（游戏可见）
  -> xinput-bridge
  -> flydigi-xinput.bin
  -> xinput1_4.dll
  -> xHaptics Engine 握把活动门控
```

引擎的 XUSB 接口留给 OpenJoystickDriver。`xinput-bridge` 读取虚拟 Xbox 手柄报告，避免与游戏争用同一接口。

## 从源码构建

需要：

- Xcode Command Line Tools（`swiftc`、`clang`、`codesign`）
- `x86_64-w64-mingw32-gcc`，用于编译 `xinput1_4.dll`

在仓库根目录执行：

```zsh
zsh MacSpaceStation/build.sh
zsh Installer/build-installer.sh
zsh Installer/build-offline-installer.sh
```

说明：

- `MacSpaceStation/build.sh` 将「飞智空间站」构建到 `/Applications/飞智空间站.app`。该脚本读取 `MacSpaceStation/AppIcon.icns`。
- `Installer/build-installer.sh` 生成 `dist/飞智驱动安装.app`。
- `Installer/build-offline-installer.sh` 生成 `dist/飞智驱动安装-离线版.app`。它需要本机已有可用的 Wine 树，或能够下载 Wine 与 OpenJoystickDriver。
- 项目图标可由 `swift assets/make-icon.swift` 重新生成，输出为 `assets/AppIcon.icns`。

开发阶段也可使用仓库根目录的 `飞智音频震动.command` 启动引擎。面向最终使用者的路径是安装程序与飞智空间站。

## 技术说明

### `wineboot --init` 与引擎启动不能重叠

若在引擎启动的同时运行 `wineboot --init`，wineserver 会死锁，引擎进程不会起来。当前启动路径在预热阶段只运行 `wineserver -p`，然后再启动 `xHaptics Engine.exe`。完成该修正以及 Wine 精简后，冷启动大约需要 5 秒。

安装官方引擎时，`Installer/install.zsh` 会单独执行 `wineboot -u` 以更新前缀。该步骤发生在安装阶段，与空间站里的引擎启动分开。

### Wine 从 1.3G 精简到 469M

`Installer/prune-wine.sh` 删除 64 位引擎不会加载的部分，包括：

- `share/wine/mono`（wine-mono）
- `share/wine/gecko`（wine-gecko）
- `lib/wine/i386-windows`（32 位 DLL）
- `lib/gstreamer-1.0` 与 `lib/libgst*.dylib`（GStreamer）
- 未使用的编解码与 SVG 库，例如 `libx265`、`libavcodec`、`libavformat`、`libavfilter`、`libaom`、`libSvtAv1Enc`、`librsvg`、`libOpenEXR`
- `share/man`

`share/wine/nls` 必须保留。删除后 wineserver 会以 `failed to load l_intl.nls` 退出。精简细节见 `Installer/README-slim.md`。

### 避免麦克风权限

`bridge.m` 只打开系统音频的 CoreAudio Process Tap。真正的麦克风采集请求会被拒绝，日志中会出现 `blocked microphone capture`。飞智空间站的 `MacSpaceStation/Info.plist` 包含 `NSAudioCaptureUsageDescription`，用于系统音频录制说明，并且有意不包含 `NSMicrophoneUsageDescription`。

后端在加载时会处理 `AVCaptureDevice` 的音频授权状态查询，使库存 `coreaudio-original.so` 在宿主应用没有麦克风用途说明时，不会弹出麦克风 TCC 提示。

## 已知限制

- 需要 Rosetta 2。引擎与当前使用的 Wine 构建为 x86_64。
- 固件更新以及引擎中的部分功能尚未测试。
- OpenJoystickDriver 需要「输入监控」权限，并需要批准其 DriverKit 扩展。
- 目前只在 Flydigi APEX 6（VID:PID `37d7:2502`）上测试。
- 只读取标准 macOS 手柄接口的游戏，在未安装 OpenJoystickDriver 时可能看不到手柄。
- 本仓库不提供官方引擎、固件或飞智空间站 Windows 版本。

故障排除见 `docs/TROUBLESHOOTING.md`。

## 许可证

本项目原创代码、脚本与文档采用 **Creative Commons Attribution-NonCommercial 4.0 International（CC BY-NC 4.0）**。

- 允许转载和修改
- 必须署名来源
- 禁止商业使用

完整文本见 `LICENSE`。Wine、OpenJoystickDriver、Flydigi 官方软件等第三方组件的权属与许可见 `NOTICE.md`。

## 免责声明

本项目为非官方互操作项目，与飞智（Flydigi）没有隶属、授权或背书关系。仓库不分发任何 Flydigi 二进制文件。请仅在合法拥有相应硬件与软件的前提下使用，并自行承担使用风险。官方引擎、固件与商标归 Flydigi 所有。
