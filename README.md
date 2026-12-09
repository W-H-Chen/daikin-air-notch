# Daikin Air Notch (`daikin-air-notch`)

A macOS menu bar, dashboard, and Dynamic Notch app for Daikin air quality sensors (`BRY88AB151K` / compatible flashed firmware), supporting both local LAN polling and **IoTCloud** MQTT discovery.

一款适用于 **大金空气检测仪 / 空气传感器（如 BRY88AB151K）** 的 macOS 菜单栏与 **Mac 灵动刘海（Dynamic Notch）** 监控工具，支持局域网直连与 **IoTCloud** 云端自动发现。

## Features / 功能特性

- **Menu Bar Live Reading / 状态栏实时读数**：支持切换显示 CO₂、TVOC、PM2.5 / PM10、温度 / 湿度。
- **Mac Dynamic Notch / Mac 灵动刘海面板**：支持三种外观（纯黑、渐变、液态玻璃，含可选实时屏幕折射效果）。
- **IoTCloud MQTT + LAN / 双通道连接**：
  - 局域网直连已刷机传感器的 HTTP 接口（可选，完全本地运行）。
  - 通过 **IoTCloud** MQTT 自动发现账号下的大金设备并获取实时状态（密码仅保存在当前会话内存中，不落盘）。
- **History & Trends / 历史走势**：本地 SQLite 记录最近 2 小时至 1 年的历史数据（存储在 `~/Library/Application Support/Daikin Air/history.sqlite`）。

## Requirements / 运行与编译环境

- macOS 13.0 or later（液态玻璃实时折射需要 macOS 14.0+ 及屏幕录制权限；刘海面板需要带刘海的内建显示屏）
- Apple Command Line Tools（`xcode-select --install`）或 Xcode

## Quick Start on a New Mac / 换机后快速构建与使用

```bash
git clone <your-repo-url>
cd daikin-air-notch
chmod +x build.sh
./build.sh
open "build/Daikin Air.app"
```

如需长期使用，可将 `build/Daikin Air.app` 拖入 `/Applications`（应用程序）文件夹，并在菜单栏图标设置面板中配置：
- 传感器局域网地址（可选，如 `192.168.1.35`）
- 或 IoTCloud MQTT 用户名与密码

## Project Structure / 目录结构

```text
daikin-air-notch/
├── Package.swift              # Swift Package manifest (macOS 13+)
├── build.sh                   # One-command script to build & sign Daikin Air.app
├── Resources/
│   └── Info.plist             # App bundle metadata & ATS local networking settings
└── Sources/
    └── DaikinAir/
        ├── DaikinAir.swift        # App entry, LAN polling, menu bar & dashboard UI
        ├── DisplayOptions.swift   # Menu bar renderer & Mac Notch window / styles
        ├── HistoryStore.swift     # Local SQLite measurement history store
        ├── IoTCloud.swift         # IoTCloud MQTT over WebSocket & MessagePack decoder
        └── NotchRefraction.swift  # ScreenCaptureKit + CoreImage liquid glass refraction
```
