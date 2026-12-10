# Changelog / 更新日志

All notable changes to **Skylight** (macOS menu bar & notch air quality monitor for **Daikin Air Sensors**) will be documented in this file.  
本文件记录 **Skylight**（面向**大金空气传感器**的 macOS 状态栏与刘海屏空气质量监测工具）的所有重要版本更新内容。

---

## [v1.23] - 2026-12-10

### 中文更新说明

#### ✨ 新功能与改进
- **全应用中英文切换**：
  - 在「设置 → 其他」新增**语言**选项（`中文` / `English`，默认 `中文`），无需重启即可实时切换独立窗口、状态栏弹窗、工具栏、刘海空气面板、历史曲线窗与关于弹窗的全部文案。
- **独立窗口主题与程序坞图标控制**：
  - 在独立窗口「设置 → 外观」顶部新增**主题**三图标分段选择器（`跟随系统` / `浅色` / `深色`，默认跟随系统，悬停展示提示气泡），仅作用于独立窗口及关于弹窗。
  - 在「显示菜单栏图标」下方新增**在程序坞显示图标**开关，实时切换 Dock 图标显示并自动记忆偏好。
- **「关于」页面与原生液态玻璃弹窗**：
  - **本地更新日志弹窗**：点击「更新日志」直接以本地弹窗展示各版本更新摘要与 `新增` / `修复` / `优化` 标签，各版本右侧「详情」直达对应 GitHub Release。
  - **鼓励一下弹窗**：新增「鼓励一下」入口，内置支付宝与微信支付收款码。
  - 弹窗移除冗余顶部标题栏与关闭按钮，采用 macOS 26 官方 `scrollEdgeEffectStyle(.soft)` + `safeAreaBar` 渐进模糊滚动边缘遮罩及液态玻璃大圆角胶囊按钮。

#### 🐛 修复与细节打磨
- 修复「关于」页底部 Star 提示条顶部左右圆角异常，改为与分割线齐平的直角，并移除文案前的橙色五角星及冗余「项目主页」按钮。

---

### English Release Notes

#### ✨ New Features & Improvements
- **Live Chinese / English Localization**:
  - Added a **Language** selector (`中文` / `English`, default `中文`) in Settings → Other that updates the entire app in real time without relaunching—covering the standalone window, menu bar popover, toolbar, notch panel, hover trend window, and About modals.
- **Standalone Window Theme & Dock Icon Toggle**:
  - Added a 3-icon **Theme** picker (`System` / `Light` / `Dark`, default `System`, with hover tooltips) at the top of Settings → Appearance in the standalone window only.
  - Added a **Show Dock Icon** switch below Show Menu Bar Icon to toggle Dock visibility on the fly and persist preference across launches.
- **About Page & Native Liquid Glass Modals**:
  - **Local Changelog Modal**: Displays structured release notes locally with `Added` / `Fixed` / `Improved` tags and direct links to each version's GitHub Release.
  - **Support Modal**: Added a **Support** button displaying bundled Alipay and WeChat Pay QR codes.
  - Removed unnecessary modal titlebar chrome and adopted official macOS 26 `scrollEdgeEffectStyle(.soft)` + `safeAreaBar` progressive blur edge effects and Liquid Glass capsule buttons.

#### 🐛 Bug Fixes & Polish
- Fixed unintended rounded top corners on the About page's Star banner (now flush 90° angles along the divider), removed the leading orange star icon, and streamlined the quick-action buttons.

---

## [v1.22] - 2026-12-10

### 中文更新说明

#### ✨ 新功能与改进
- **连接设置全面升级（独立窗口与状态栏窗口同步）**：
  - 顶部新增**当前连接状态**展示（`局域网` / `Cloud` / `离线`）与**数据源**下拉切换，支持 `自动（动态展示当前数据源）` 及指定单个局域网地址或 MQTT 账号。
  - 支持添加并管理**多个局域网地址**与**多个 IoTCloud MQTT 账号**：点击「添加地址」/「添加MQTT」展开表单，保存时按钮显示加载状态并验证连接，成功后以状态圆点胶囊展示并支持一键 `×` 删除，同时自动同步刷新数据源列表。
  - **IoTCloud 多节点支持**：新增 `China · 中国`（`mqtt.fjrcn.cn`，默认）与 `US · 美国`（`mqtt.fjrcn.com`）节点切换；优化默认用户名输入交互（灰色默认展示、点击即清空、直接输密码自动沿用）。
- **开机自启**：
  - 在「设置 → 其他」中新增原生 **开机自启** 开关（基于 macOS `SMAppService`），支持实时同步登录项状态与快捷跳转系统设置授权。
- **新增「关于」设置页**：
  - 展示应用图标、当前版本号、GitHub 仓库地址（`W-H-Chen/daikin-air-notch`），提供检查更新、项目主页、更新日志与发布版本快捷入口。

#### 🐛 修复
- **应用图标缓存修复**：优化 `build.sh` 为临时目录完整组装后原子替换 `.app` 并刷新 LaunchServices，修复打包后 Finder 偶发显示默认空白图标的问题。

---

### English Release Notes

#### ✨ New Features & Improvements
- **Upgraded Connection Settings (Synced Across Popover & Standalone Window)**:
  - Added a live **Connection Status** badge (`LAN` / `Cloud` / `Offline`) and a **Data Source** dropdown at the top of Connection Settings, supporting `Auto` (dynamically showing the active source) or pinning to a specific LAN endpoint or MQTT account.
  - Added **multi-endpoint LAN** and **multi-account IoTCloud MQTT** management with expandable add forms, loading & verification states on save, status-dot pills with one-click removal, and automatic Data Source menu updates.
  - Added **IoTCloud Regional Node** selection (`China · mqtt.fjrcn.cn` by default and `US · mqtt.fjrcn.com`) along with streamlined default username input handling.
- **Launch at Login**:
  - Added a native **Launch at Login** toggle in Settings → Other powered by macOS `SMAppService`, with automatic status sync and direct System Settings link when approval is required.
- **New About Page**:
  - Added an **About** tab in Settings displaying the app icon, version number, GitHub repository (`W-H-Chen/daikin-air-notch`), and quick links for Releases, Changelog, and Star.

#### 🐛 Bug Fixes
- **App Icon Cache Fix**: Updated `build.sh` to assemble `.app` bundles in a staging directory before atomic swap and LaunchServices refresh, preventing Finder from caching a blank placeholder icon during builds.

---

## [v1.21] - 2026-12-10

### 中文更新说明

**Skylight** 是专为**大金空气传感器**（如 BRY88 系列等）打造的原生 macOS 状态栏与刘海屏空气质量监测应用。

#### ✨ 核心功能与界面升级
- **macOS 原生液态玻璃（Liquid Glass）视觉重构**：
  - 全面采用 macOS 26+ 官方原生液态玻璃组件，包括 Apple 日历同款胶囊分段选择器（`NSSegmentedControl`）、胶囊液态玻璃下拉菜单与大圆角胶囊按钮。
  - 状态栏小面板支持 **正常 / 高斯模糊 / 液态玻璃** 三种窗口背景自由切换。
- **刘海空气面板（Notch Air Panel）**：
  - 支持带刘海的 MacBook 内建显示屏，鼠标悬停刘海区域自动优雅展开实时空气读数。
  - 提供 **纯黑 / 渐变 / 液态玻璃** 三种刘海外观风格，支持刘海投影开关。
  - 液态玻璃风格支持屏幕录制实时边缘折射，并提供 **背景压暗 / 高斯模糊 / 顶部黑晕** 三项精细滑块调节与一键恢复默认。
- **多指标实时监测与历史趋势分析**：
  - 实时展示 **PM2.5、PM10、CO₂、温度、湿度、TVOC** 六项空气质量指标与舒适度分级色带。
  - 本地 SQLite 数据库自动归档历史数据，支持 **24h / 7天 / 30天 / 6个月 / 全部** 周期交互式面积渐变走势图与最低/平均/最高统计。
  - 状态栏小面板悬停任意指标卡片即可在侧边弹出实时趋势小窗；独立大窗口点击卡片可查看全尺寸交互详情。
- **双通道连接与灵活采样**：
  - 同时支持 **局域网直连** 与 **IoTCloud（MQTT）自动发现多设备**，支持手动选择或自动优选在线传感器。
  - 支持预设（5s ～ 2小时）及自定义单位（秒/分/时/天）的数据读取间隔，并可自定义状态栏常驻显示指标。
- **自适应窗口与像素级对齐**：
  - 独立窗口切换「空气数据」与「设置」时自动平滑伸缩窗口尺寸（类似系统设置体验），消除设置页大面积空白；切回空气数据时自动恢复上次窗口大小。
  - 以系统红绿灯边距为基准，统一校准顶部工具栏液态玻璃外边框、四周留白及内部组件对齐。

#### 🐛 修复与性能优化
- **修复闪退**：解决独立窗口在「空气数据」与「设置」之间切换时可能触发的布局闪退问题。
- **SQLite 查询缓存与 WAL 模式**：为历史曲线查询增加内存缓存并启用 SQLite WAL 模式，彻底消除主线程高频查询导致的卡顿。
- **渲染与后台开销优化**：增加菜单栏读数位图缓存、消除刘海鼠标轮询高频异步任务分配、优化实时折射截屏帧率，并在 MQTT 收齐设备读数后提前收敛返回，大幅降低 CPU/GPU 占用。

---

### English Release Notes

**Skylight** is a native macOS menu bar and notch air quality monitor built specifically for **Daikin Air Sensors** (such as the BRY88 series).

#### ✨ Features & UI Redesign
- **Native macOS Liquid Glass UI**:
  - Adopted official macOS 26+ Liquid Glass controls across the app, including native capsule segmented tab bars (`NSSegmentedControl`), glass dropdown menus, and capsule buttons.
  - Added **Normal / Gaussian Blur / Liquid Glass** background styles for the menu bar popover.
- **Notch Air Panel**:
  - Hover over the MacBook notch to smoothly reveal live indoor air quality readings.
  - Supports **Pure Black / Gradient / Liquid Glass** styles with optional drop shadow.
  - Liquid Glass notch supports live screen-edge refraction (via Screen Recording permission) with customizable **Darkening / Gaussian Blur / Top Halo** sliders and one-click reset.
- **Real-Time Monitoring & Historical Charts**:
  - Tracks **PM2.5, PM10, CO₂, Temperature, Humidity, and TVOC** with color-coded comfort bands.
  - Automatically archives readings to a local SQLite database with interactive gradient area charts and min/avg/max statistics across **24h / 7D / 30D / 6M / All** ranges.
  - Hover any card in the menu bar popover for a side trend popup, or click any card in the standalone window for a detailed interactive view.
- **Dual-Channel Connectivity & Flexible Polling**:
  - Supports both **Local LAN** direct polling and **IoTCloud (MQTT)** multi-device auto-discovery with automatic or manual sensor selection.
  - Configurable polling intervals (5s to 2h or custom seconds/minutes/hours/days) and customizable menu bar readout display.
- **Adaptive Window Sizing & Alignment**:
  - Smoothly resizes the standalone window when switching between Air Data and Settings (System Settings style), remembering your preferred dashboard window size.
  - Pixel-aligned margins across the traffic lights, top-right glass segmented control, and all content panels.

#### 🐛 Bug Fixes & Performance
- **Crash Fix**: Fixed a crash when switching between Air Data and Settings in the standalone window.
- **Database & Rendering Optimization**: Added in-memory caching for history chart queries with SQLite WAL mode, cached menu bar bitmap rendering, removed per-tick Task allocations in notch pointer tracking, tuned live refraction capture cadence, and enabled early MQTT return once all device readings arrive.
