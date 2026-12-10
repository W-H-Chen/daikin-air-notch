<div align="center">

<img src="Resources/AppIcon-warm.png" alt="Skylight App Icon" width="96" height="96" />

# Skylight

**Native macOS Liquid Glass Dynamic Notch & Menu Bar Air Quality Monitor for Daikin Air Sensors**

[简体中文](README.md) | **English**

[![macOS](https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple&logoColor=white)](https://github.com/W-H-Chen/daikin-air-notch/releases)
[![Architecture](https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-blue)](https://github.com/W-H-Chen/daikin-air-notch/releases)
[![Release](https://img.shields.io/github/v/release/W-H-Chen/daikin-air-notch?color=orange)](https://github.com/W-H-Chen/daikin-air-notch/releases)
[![Changelog](https://img.shields.io/badge/Changelog-v1.23-green)](CHANGELOG.md)

</div>

---

**Skylight** is a native macOS desktop utility built with Swift for monitoring indoor air quality from **Daikin Air Sensors** (such as the `BRY88AB151K` / BRY88 series with LAN & IoTCloud firmware). Designed around macOS native **Liquid Glass** aesthetics, it brings real-time readings to your **Menu Bar**, **MacBook Notch**, and **Standalone Dashboard** with full local lifetime history charts.

## Real-World Showcase

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/photo-menubar-popover.jpg" alt="Real-world photo: Menu Bar Popover and Hover Trend" width="100%" /><br />
      <sub><b>Menu Bar Popover & Hover Trend</b> — Translucent glass cards with side history chart</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/photo-notch-liquid-glass.jpg" alt="Real-world photo: Liquid Glass Dynamic Notch" width="100%" /><br />
      <sub><b>Optical Liquid Glass Notch</b> — Live screen-edge refraction right under the MacBook notch</sub>
    </td>
  </tr>
</table>

---

## Preview

### 1. Menu Bar & Hover Trend Preview

<p align="center">
  <img src="docs/screenshots/menubar-popover-trend.jpg" alt="Menu Bar Popover and Side Hover Trend Window" width="88%" />
</p>
<p align="center"><em>Live menu bar readout + compact popover: hover over any metric card to reveal a side trend popup (24h / 7D / 30D / 6M / All) with min, average, and max stats.</em></p>

### 2. Dynamic Notch Air Panel

Hover over your MacBook's notch to smoothly reveal live indoor air quality readings. Choose from **Pure Black**, **Gradient**, or **Optical Liquid Glass** (with live screen-edge refraction and customizable darkening, Gaussian blur, and top halo sliders).

| Style 1 · Pure Black | Style 2 · Gradient | Style 3 · Optical Liquid Glass |
| :---: | :---: | :---: |
| <img src="docs/screenshots/notch-pure-black.jpg" alt="Notch Air Panel - Pure Black Style" width="100%" /> | <img src="docs/screenshots/notch-gradient.jpg" alt="Notch Air Panel - Gradient Style" width="100%" /> | <img src="docs/screenshots/notch-liquid-glass.jpg" alt="Notch Air Panel - Optical Liquid Glass Style" width="100%" /> |

### 3. Standalone Dashboard Window

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/dashboard-window.png" alt="Skylight Standalone Dashboard Window (Light Mode)" width="100%" /><br />
      <sub><b>Overview Dashboard (Light Mode)</b> — Real-time PM2.5, PM10, CO₂, Temperature, Humidity, and TVOC with comfort bands & trend lines</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/dashboard-window-detail.png" alt="Skylight Standalone Dashboard Detail Modal (Dark Mode)" width="100%" /><br />
      <sub><b>Interactive Metric Detail (Dark Mode)</b> — Click any card for full-size history curves with Min / Avg / Max & sample count</sub>
    </td>
  </tr>
</table>

---

## Key Features

- **Menu Bar & Hover Trend Popups**
  - Customizable persistent menu bar readouts (**Temperature / Humidity**, **CO₂**, **TVOC**, **PM2.5 / PM10**).
  - Three popover background styles: **Normal**, **Gaussian Blur**, and **Liquid Glass**.
  - Hover over any metric card in the popover to automatically display a side trend popup with min/avg/max statistics.
- **Optical Liquid Glass Dynamic Notch**
  - Seamlessly expands when hovering over the MacBook notch.
  - Three visual styles: **Pure Black**, **Gradient**, and **Liquid Glass** (supporting real-time screen-edge refraction, drop shadow toggle, and fine-tuning sliders for darkening, Gaussian blur, and top halo).
- **Standalone Dashboard & Full Lifetime Local History**
  - Automatically archives all sampled readings to a local SQLite database (`~/Library/Application Support/Skylight/history.sqlite`) using WAL mode and in-memory query caching.
  - Interactive gradient area charts across **24h / 7D / 30D / 6M / All** ranges, with smooth data migration from legacy `Daikin Air`.
- **Dual-Channel Connectivity (LAN + IoTCloud MQTT)**
  - Manage **multiple LAN sensor endpoints** and **multiple IoTCloud MQTT accounts** (`China · mqtt.fjrcn.cn` and `US · mqtt.fjrcn.com` nodes) with automatic device discovery.
  - Switch between **Auto** (prefers active online source) or pin to a specific LAN/MQTT source.
- **Native macOS Experience & Customization**
  - Native macOS 26+ Liquid Glass controls (capsule segmented pickers, glass menus, progressive blur scroll edges).
  - Standalone window **Theme** switcher (`System` / `Light` / `Dark`), **Menu Bar Icon** & **Dock Icon** toggles, selectable **App Icons** (Warm / Aurora), and native **Launch at Login** (`SMAppService`).
  - **Live Bilingual UI**: Switch between `中文` and `English` on the fly without restarting.

---

## Interface Gallery

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/settings-appearance-dark.png" alt="Appearance Settings in Dark Mode" width="100%" /><br />
      <sub><b>Appearance Settings (Dark Mode)</b> — Theme, popover style, Dock/Menu Bar icons, App icon picker, and Notch Liquid Glass sliders</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/settings-connection.png" alt="Connection Settings in Standalone Window" width="100%" /><br />
      <sub><b>Connection Settings</b> — Live connection badge, Data Source selector, multi-LAN & multi-IoTCloud MQTT management</sub>
    </td>
  </tr>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/popover-connection.png" alt="Popover Connection Settings" width="75%" /><br />
      <sub><b>Compact Popover Connection Setup</b> — Quick LAN & IoTCloud node configuration right from the menu bar</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/popover-other-glass.png" alt="Popover Other Settings with Liquid Glass Background" width="85%" /><br />
      <sub><b>Liquid Glass Popover & General Settings</b> — Live Chinese/English switch, Launch at Login, and flexible polling intervals</sub>
    </td>
  </tr>
</table>

<p align="center">
  <img src="docs/screenshots/about-changelog.jpg" alt="About Page and Local Changelog Modal" width="88%" />
</p>
<p align="center"><em>About page with update checker and built-in local Changelog modal.</em></p>

---

## Requirements

- **macOS 13.0 (Ventura)** or later
- **Universal Binary** — native support for both **Apple Silicon** and **Intel** Macs (2020+)
- **macOS 26+**: Automatically enables official system Liquid Glass components
- *(Optional)* **Screen Recording permission**: Only required if you enable live screen-edge refraction in the *Liquid Glass* notch style

## Installation & Quick Start

### Option 1: Download Prebuilt App
Download the latest release from the [GitHub Releases](https://github.com/W-H-Chen/daikin-air-notch/releases) page, move `Skylight.app` to `/Applications`, and launch it.

### Option 2: Build from Source

```bash
git clone https://github.com/W-H-Chen/daikin-air-notch.git
cd daikin-air-notch
chmod +x build.sh
./build.sh
open "build/Skylight.app"
```

## Privacy & Local Storage

- **History Database**: Stored locally at `~/Library/Application Support/Skylight/history.sqlite` (no third-party analytics or telemetry).
- **MQTT Credentials**: IoTCloud MQTT passwords are kept strictly in runtime session memory and are **never written to disk**.

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for the full release history.

## Related Links & Acknowledgements

Skylight integrates with the firmware, community MQTT service, and IoTCloud platform provided by the following projects — many thanks to their contributors:

- **Phicomm-IO / Community Firmware & Docs**: [https://phicomm-io.github.io](https://phicomm-io.github.io)
- **IoTCloud Community MQTT**: [https://github.com/phicomm-io/iotcloud-community-mqtt](https://github.com/phicomm-io/iotcloud-community-mqtt)
- **IoTCloud Web Console**: [https://mqtt.fjrcn.cn/#/login](https://mqtt.fjrcn.cn/#/login)
