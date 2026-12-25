# 故障排除

本文说明在 Apple Silicon Mac 上安装并运行本项目时的常见问题。运行时文件默认位于：

`~/Library/Application Support/FlydigiMac/`

更完整的架构说明见仓库根目录的 `README.md`。

## 驱动无法启动或启动超时

1. 打开日志：

   `~/Library/Application Support/FlydigiMac/loopback.log`

   同时查看：

   `~/Library/Application Support/FlydigiMac/xinput-bridge.log`

   `~/Library/Application Support/FlydigiMac/install.log`

2. 结束残留的 Wine 与桥接进程后再从飞智空间站重新启动驱动。可在终端执行：

   ```zsh
   pkill -f 'xHaptics Engine.exe' || true
   pkill -f '/FlydigiMac/xinput-bridge' || true
   pkill -f 'Application Support/FlydigiMac/Wine/bin/wineserver' || true
   ```

3. 不要手动运行 `wineboot --init`。该命令若与引擎启动重叠，会与 wineserver 死锁，引擎进程不会起来。空间站预热只运行 `wineserver -p`。

4. 确认配置文件存在且路径有效：

   `~/Library/Application Support/FlydigiMac/config.json`

   其中应包含 `support`、`wineRoot`、`prefix`、`bridge` 四个字段。

5. 冷启动在完成 Wine 精简与启动顺序修正后大约需要 5 秒。若超过约 90 秒仍无响应，按上面步骤查看日志并清理残留进程。

## 手柄已连接但没有震动

1. 打开飞智空间站，确认会话状态为 `Running`。状态行通常显示为 `Running` 或 `Running · realtime-audio`。
2. 确认空间站显示手柄已连接，且 USB 设备为 Flydigi APEX 6（VID:PID `37d7:2502`）。
3. 确认系统正在播放声音。音频触觉依赖系统输出；静音或没有音频时，声感模式不会产生震动。
4. 确认已打开「启用实时音频触觉」，并且握把或扳机一侧不是「关闭」。
5. 若第一次使用时系统询问「系统音频录制」，需要允许。该权限用于 CoreAudio Process Tap，与麦克风无关。
6. 查看 `loopback.log` 中是否出现 `[FD] loopback backend ready`，以及回环采集相关的 `capture create` / `capture start` 记录。

## 游戏看不到手柄

macOS 游戏通常只识别系统提供的标准手柄接口。本项目把 APEX 6 的 XUSB 接口留给 OpenJoystickDriver，由后者创建虚拟手柄。

1. 安装 OpenJoystickDriver：https://openjoystickdriver.net/
2. 打开「系统设置」，为 OpenJoystickDriver 授予「输入监控」。
3. 允许 OpenJoystickDriver 的 DriverKit 扩展。若系统提示需要重启或在「隐私与安全性」中批准扩展，按提示完成。
4. 连接手柄后，在 OpenJoystickDriver 中确认设备已被识别，然后再启动游戏。

未安装 OpenJoystickDriver 时，飞智引擎仍可能通过本项目的 XInput 桥接保持触觉会话，但只读取标准 macOS 手柄接口的游戏可能看不到这只手柄。

## macOS 弹出麦克风权限

正常情况下不应出现麦克风权限请求。音频通路只打开系统音频的 CoreAudio Process Tap，`bridge.m` 会拒绝真正的麦克风采集。飞智空间站的 `Info.plist` 有意不包含 `NSMicrophoneUsageDescription`。

若仍然出现麦克风权限提示，请记录系统版本、提示来源的应用名称，以及 `loopback.log` 中的相关行，并向本项目报告。

## 完全重置

先停止驱动并结束残留进程，然后删除运行时目录。这会移除 Wine、引擎前缀、桥接程序、日志和 `config.json`。官方引擎需要重新由安装程序写入。

```zsh
pkill -f 'xHaptics Engine.exe' || true
pkill -f '/FlydigiMac/xinput-bridge' || true
pkill -f 'Application Support/FlydigiMac/Wine/bin/wineserver' || true
rm -rf "$HOME/Library/Application Support/FlydigiMac"
```

空间站自定义预设位于另一目录，需要时可一并删除：

```zsh
rm -rf "$HOME/Library/Application Support/FlydigiMacStation"
```

应用程序本身需要单独移除：

- `/Applications/飞智空间站.app`（若安装时改过位置，以实际路径为准）
- `/Applications/OpenJoystickDriver.app`（若曾安装）

重置后重新运行 `飞智驱动安装.app` 或 `飞智驱动安装-离线版.app`，并再次提供官方飞智引擎安装包或已安装的引擎文件夹。
