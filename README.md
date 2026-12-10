# Skylight

> **macOS 液态玻璃灵动刘海（Liquid Glass Dynamic Notch）· 现已原生支持大金空气传感器（Daikin `BRY88AB151K` / IoTCloud / 局域网）实时监测**

**Skylight** 是一款面向 Mac 的**液态玻璃灵动刘海（Dynamic Notch）与状态栏空间工具**。当前核心支持 **大金空气检测仪 / 空气传感器（如 `BRY88AB151K` 刷机固件）** 的局域网直连与 **IoTCloud** MQTT 自动发现及长期历史曲线，后续将持续扩展更多灵动刘海桌面效率与智能家居模块。

## Features / 功能特性

- **Optical Liquid Glass Notch / 光学液态玻璃灵动刘海**：支持纯黑、渐变、以及可实时自定义压暗、高斯模糊与 16-bit 弧形黑晕的光学折射液态玻璃风格。
- **Menu Bar & Hover Trend Preview / 状态栏实时读数与悬停历史浮窗**：状态栏支持 CO₂、TVOC、PM2.5 / PM10、温度 / 湿度显示；弹窗内悬停任意指标即可根据屏幕空间自动向侧边弹出 `24h / 7天 / 30天 / 6个月 / 全部` 渐变历史走势与极值统计。
- **IoTCloud MQTT + LAN / 双通道连接**：支持局域网 HTTP 直连与 IoTCloud MQTT 自动发现（密码仅保留在当前会话内存，不落盘）。
- **Full Lifetime History / 本地全周期历史记录**：本地 SQLite 自动归档并支持从 `Daikin Air` 旧数据平滑迁移（存储于 `~/Library/Application Support/Skylight/history.sqlite`）。

## Requirements / 运行环境

- macOS 13.0 及以上（Universal Binary 通用架构，原生支持 2020 年起所有 Intel 与 Apple Silicon Mac；macOS 26+ 自动启用系统官方 Liquid Glass 组件）

## Quick Start / 快速构建与运行

```bash
cd daikin-air-notch
chmod +x build.sh
./build.sh
open "build/Skylight.app"
```
