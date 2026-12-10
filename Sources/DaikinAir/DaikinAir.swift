import SwiftUI
import AppKit
import QuartzCore
import Charts
import Foundation
import CoreFoundation
import ServiceManagement

import Combine

var titles: [String] {
    ["CO₂", "PM2.5", "PM10", L10n.t("温度", "Temp"), L10n.t("湿度", "Humidity"), "TVOC"]
}
let ids = ["co2", "pm25", "pm10", "temperature", "humidity", "tvoc"]
let units = ["ppm", "µg/m³", "µg/m³", "°C", "%", "ppb"]
let refreshPresets = [5, 30, 60, 120, 300, 600, 1800, 3600, 7200]
let customRefreshTag = -1

func refreshPresetLabel(_ seconds: Int) -> String {
    switch seconds {
    case 5: return "5s"
    case 30: return "30s"
    case 60: return L10n.t("1分钟", "1m")
    case 120: return L10n.t("2分钟", "2m")
    case 300: return L10n.t("5分钟", "5m")
    case 600: return L10n.t("10分钟", "10m")
    case 1800: return L10n.t("30分钟", "30m")
    case 3600: return L10n.t("1小时", "1h")
    case 7200: return L10n.t("2小时", "2h")
    default: return "\(seconds)s"
    }
}

enum RefreshUnit: String, CaseIterable, Identifiable {
    case seconds, minutes, hours, days

    var id: Self { self }
    var title: String {
        switch self {
        case .seconds: return L10n.t("秒", "s")
        case .minutes: return L10n.t("分", "m")
        case .hours: return L10n.t("时", "h")
        case .days: return L10n.t("天", "d")
        }
    }
    var multiplier: Int {
        switch self {
        case .seconds: return 1
        case .minutes: return 60
        case .hours: return 3600
        case .days: return 86400
        }
    }
}

enum ConnectionChannel: Equatable {
    case lan, mqtt, offline

    var notchTitle: String {
        switch self {
        case .lan: return L10n.t("局域网", "LAN")
        case .mqtt: return "MQTT"
        case .offline: return L10n.t("离线", "Offline")
        }
    }

    var statusTitle: String {
        switch self {
        case .lan: return L10n.t("局域网", "LAN")
        case .mqtt: return "Cloud"
        case .offline: return L10n.t("离线", "Offline")
        }
    }

    var autoSourceTitle: String {
        switch self {
        case .lan: return L10n.t("局域网", "LAN")
        case .mqtt: return "IoTCloud"
        case .offline: return L10n.t("离线", "Offline")
        }
    }
}

struct LANEndpoint: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var urlString: String
    var deviceID: String?

    init(urlString: String, deviceID: String? = nil) {
        self.id = urlString
        self.urlString = urlString
        self.deviceID = deviceID
    }

    var url: URL? {
        server(urlString)
    }

    var displayAddress: String {
        if urlString.hasPrefix("http://") {
            return String(urlString.dropFirst("http://".count))
        }
        return urlString
    }
}

enum DataSourceChoice: Equatable, Hashable, Codable {
    case auto
    case lan(String)
    case cloud(String)
}

enum PopoverBackgroundStyle: String, CaseIterable, Identifiable {
    case normal, blur, liquid

    var id: Self { self }
    var title: String {
        switch self {
        case .normal: return L10n.t("正常", "Standard")
        case .blur: return L10n.t("高斯模糊", "Blur")
        case .liquid: return L10n.t("液态玻璃", "Liquid Glass")
        }
    }
}

enum SettingsCategory: String, CaseIterable, Identifiable {
    case connection, appearance, other, about

    var id: Self { self }
    var title: String {
        switch self {
        case .connection: return L10n.t("连接", "Connection")
        case .appearance: return L10n.t("外观", "Appearance")
        case .other: return L10n.t("其他", "Other")
        case .about: return L10n.t("关于", "About")
        }
    }
}

enum AppIconChoice: String, CaseIterable, Identifiable {
    case warm
    case aurora

    var id: Self { self }

    var title: String {
        switch self {
        case .warm: return L10n.t("暮光（默认）", "Twilight (Default)")
        case .aurora: return L10n.t("极光", "Aurora")
        }
    }

    private var resourceName: String {
        switch self {
        case .warm: return "AppIcon-warm"
        case .aurora: return "AppIcon-aurora"
        }
    }

    @MainActor private static var imageCache: [AppIconChoice: NSImage] = [:]

    @MainActor
    var image: NSImage? {
        if let cached = Self.imageCache[self] { return cached }
        if let url = Bundle.main.url(forResource: resourceName, withExtension: "png"),
           let loaded = NSImage(contentsOf: url) {
            Self.imageCache[self] = loaded
            return loaded
        }
        return nil
    }

    @MainActor
    func applyToApplication(persistBundleIcon: Bool) {
        guard let iconImage = image else { return }
        NSApp.applicationIconImage = iconImage
        guard persistBundleIcon else { return }
        let bundlePath = Bundle.main.bundlePath
        guard bundlePath.hasSuffix(".app") else { return }
        let customIcon: NSImage? = (self == .warm) ? nil : (iconImage.copy() as? NSImage)
        DispatchQueue.global(qos: .utility).async {
            NSWorkspace.shared.setIcon(customIcon, forFile: bundlePath, options: [])
        }
    }
}
struct Reading {
    var text = "—"
    var number: Double?
    var missing = false
}

func readingsFromObject(_ object: [String: Any]) -> [Reading]? {
    let state = object["data"] as? [String: Any] ?? object
    let sensors = state["sensors"] as? [String: Any] ?? [:]
    guard !sensors.isEmpty || ids.contains(where: { state[$0] != nil }) else { return nil }
    return ids.enumerated().map { index, id in
        let sensor = sensors[id] as? [String: Any]
        let raw = sensor == nil ? state[id] : sensor?["value"]
        let valid = sensor == nil ? state["sensor_valid"] as? Bool == true : sensor?["valid"] as? Bool == true
        guard valid, let number = raw as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite else {
            return Reading(missing: sensors[id] == nil && state[id] == nil)
        }
        let format = ["temperature", "humidity"].contains(id) ? "%.1f" : "%.0f"
        let value = number.doubleValue
        let unit = sensor?["unit"] as? String ?? units[index]
        return Reading(text: String(format: format, value) + " " + unit, number: value)
    }
}

struct LocalSnapshot {
    let deviceID: String?
    let readings: [Reading]
}

func fetch(_ base: URL) async -> LocalSnapshot? {
    var request = URLRequest(url: base.appendingPathComponent("api/v1/command"), timeoutInterval: 4)
    request.httpMethod = "POST"
    for binary in [false, true] {
        request.setValue(binary ? "application/msgpack" : "application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = statusQuery(String(UUID().uuidString.prefix(12)), binary: binary)
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let decoded = decodeDeviceObject(data), let readings = readingsFromObject(decoded.object) else {
                continue
            }
            let state = decoded.object["data"] as? [String: Any] ?? decoded.object
            let identity = state["identity"] as? [String: Any] ?? state
            let id = deviceID(identity["device_id"] as? String ?? identity["mac"] as? String)
            return LocalSnapshot(deviceID: id, readings: readings)
        } catch {
            return nil
        }
    }
    return nil
}

func server(_ input: String) -> URL? {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    let address = trimmed.contains("://") ? trimmed : "http://" + trimmed
    guard let parts = URLComponents(string: address), ["http","https"].contains(parts.scheme),
          let host = parts.host, !host.isEmpty, parts.user == nil, parts.password == nil,
          parts.path.isEmpty || parts.path == "/", parts.query == nil, parts.fragment == nil
    else { return nil }
    return parts.url
}

struct Sample: Identifiable {
    let id: Date
    let value: Double
    let segment: Int
}

struct MetricHistory {
    var samples: [Sample] = []
    private var segment = 0
    private var interrupted = false

    mutating func record(_ value: Double?, at now: Date, interval: Int) {
        samples.removeAll { now.timeIntervalSince($0.id) > 7200 }
        guard let value else { interrupted = true; return }
        if interrupted || samples.last.map({ now.timeIntervalSince($0.id) > Double(interval) * 1.75 }) == true {
            segment += 1
        }
        interrupted = false
        samples.append(Sample(id: now, value: value, segment: segment))
    }
}

struct DeviceDisplay {
    private static let notchFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy/MM/dd HH:mm"
        return formatter
    }()

    var name: String
    var readings = ids.map { _ in Reading() }
    var history = ids.map { _ in MetricHistory() }
    var detail = L10n.t("等待设备读数", "Waiting for readings")
    var stale = true
    var channel: ConnectionChannel = .offline
    var updatedAt: Date?

    var notchTimestampText: String {
        guard let updatedAt else { return "" }
        return L10n.t("已更新 · ", "Updated · ") + Self.notchFormatter.string(from: updatedAt)
    }

    mutating func update(_ values: [Reading]?, source: String, fresh: Bool, unavailable: String,
                         interval: Int, now: Date = Date(), isLAN: Bool = false) {
        for index in history.indices {
            history[index].record(fresh ? values?[index].number : nil, at: now, interval: interval)
        }
        guard let values else {
            stale = true
            channel = .offline
            detail = unavailable + (readings.contains { $0.number != nil } ? L10n.t(" · 离线", " · Offline") : "")
            return
        }
        readings = values
        stale = !fresh
        guard fresh else {
            channel = .offline
            detail = unavailable + L10n.t(" · 缓存读数", " · Cached")
            return
        }
        guard values.contains(where: { $0.number != nil }) else {
            channel = .offline
            detail = source + L10n.t(" · 暂无有效读数", " · No valid readings")
            return
        }
        channel = isLAN ? .lan : .mqtt
        updatedAt = now
        detail = source + " · " + now.formatted(date: .omitted, time: .standard)
    }
}

@MainActor final class Meter: ObservableObject {
    private static let lanEndpointsKey = "lanEndpoints"
    private static let dataSourceKey = "dataSourceChoice"
    private static let lastCloudUsernameKey = "lastCloudUsername"
    private static let fallbackDefaultUsername = "W-H-Chen"

    @Published private(set) var lanEntries: [LANEndpoint] = []
    @Published private(set) var lanOnline: [String: Bool] = [:]
    @Published private(set) var cloudAccounts: [CloudAccount] = []
    @Published private(set) var cloudOnline: [String: Bool] = [:]
    @Published private(set) var dataSource: DataSourceChoice = .auto

    @Published var isAddingLAN = false
    @Published var lanDraftAddress = ""
    @Published var lanAddingBusy = false
    @Published var lanError = ""

    @Published var isAddingCloud = false
    @Published var cloudDraftNode: CloudNode = .china
    @Published var cloudDraftUsername = ""
    @Published var cloudUsingDefaultUsername = true
    @Published var cloudDraftPassword = ""
    @Published var cloudAddingBusy = false
    @Published var cloudError = ""
    @Published private(set) var defaultCloudUsername: String = Meter.fallbackDefaultUsername

    @Published private(set) var devices: [String: DeviceDisplay] = [:]
    @Published private(set) var preferred = UserDefaults.standard.string(forKey: "selectedSensor")
    @Published var editing = false
    @Published var busy = false
    @Published private(set) var cloudStatus = ""
    @Published private(set) var refreshInterval = 30
    @Published var customRefreshMode = UserDefaults.standard.bool(forKey: "customRefreshMode") {
        didSet {
            UserDefaults.standard.set(customRefreshMode, forKey: "customRefreshMode")
            if customRefreshMode { applyCustomRefresh() }
        }
    }
    @Published var customRefreshText = UserDefaults.standard.string(forKey: "customRefreshText") ?? "15" {
        didSet {
            let filtered = customRefreshText.filter(\.isNumber)
            if filtered != customRefreshText {
                customRefreshText = filtered
                return
            }
            UserDefaults.standard.set(customRefreshText, forKey: "customRefreshText")
            if customRefreshMode { applyCustomRefresh() }
        }
    }
    @Published var customRefreshUnit = RefreshUnit(rawValue: UserDefaults.standard.string(forKey: "customRefreshUnit") ?? "") ?? .seconds {
        didSet {
            UserDefaults.standard.set(customRefreshUnit.rawValue, forKey: "customRefreshUnit")
            if customRefreshMode { applyCustomRefresh() }
        }
    }
    @Published private(set) var historyRevision = 0
    @Published var overviewRange: HistoryRange = .day
    @Published var detail: MetricDetailTarget?
    @Published var menuReading = MenuReading(rawValue: UserDefaults.standard.string(forKey: "menuReading") ?? "") ?? .co2 {
        didSet { UserDefaults.standard.set(menuReading.rawValue, forKey: "menuReading") }
    }
    @Published var notchEnabled = UserDefaults.standard.object(forKey: "notchEnabled") as? Bool ?? true {
        didSet { UserDefaults.standard.set(notchEnabled, forKey: "notchEnabled") }
    }
    @Published var notchStyle = NotchStyle(rawValue: UserDefaults.standard.string(forKey: "notchStyle") ?? "") ?? .gradient {
        didSet { UserDefaults.standard.set(notchStyle.rawValue, forKey: "notchStyle") }
    }
    @Published var notchShadow = UserDefaults.standard.object(forKey: "notchShadow") as? Bool ?? true {
        didSet { UserDefaults.standard.set(notchShadow, forKey: "notchShadow") }
    }
    @Published var showMenuBarIcon = UserDefaults.standard.bool(forKey: "showMenuBarIcon") {
        didSet { UserDefaults.standard.set(showMenuBarIcon, forKey: "showMenuBarIcon") }
    }
    @Published var appIcon = AppIconChoice(rawValue: UserDefaults.standard.string(forKey: "appIcon") ?? "") ?? .warm {
        didSet {
            UserDefaults.standard.set(appIcon.rawValue, forKey: "appIcon")
            appIcon.applyToApplication(persistBundleIcon: true)
        }
    }
    @Published var popoverBackground = PopoverBackgroundStyle(
        rawValue: UserDefaults.standard.string(forKey: "popoverBackground") ?? ""
    ) ?? .liquid {
        didSet { UserDefaults.standard.set(popoverBackground.rawValue, forKey: "popoverBackground") }
    }
    @Published var settingsCategory: SettingsCategory = .connection
    static let defaultLiquidDarkening = 0.70
    static let defaultLiquidBlur = 0.10
    static let defaultLiquidHalo = 0.70

    @Published var liquidDarkening: Double = {
        if let v = UserDefaults.standard.object(forKey: "liquidDarkening") as? Double { return min(1, max(0, v)) }
        return Meter.defaultLiquidDarkening
    }() {
        didSet { UserDefaults.standard.set(liquidDarkening, forKey: "liquidDarkening") }
    }
    @Published var liquidBlur: Double = {
        if let v = UserDefaults.standard.object(forKey: "liquidBlur") as? Double { return min(1, max(0, v)) }
        return Meter.defaultLiquidBlur
    }() {
        didSet { UserDefaults.standard.set(liquidBlur, forKey: "liquidBlur") }
    }
    @Published var liquidHalo: Double = {
        if let v = UserDefaults.standard.object(forKey: "liquidHalo") as? Double { return min(1, max(0, v)) }
        return Meter.defaultLiquidHalo
    }() {
        didSet { UserDefaults.standard.set(liquidHalo, forKey: "liquidHalo") }
    }
    @Published var refractionRetryToken = 0
    @Published private(set) var refractionPermission = CGPreflightScreenCaptureAccess()
    @Published private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published private(set) var launchAtLoginRequiresApproval = SMAppService.mainApp.status == .requiresApproval
    @Published private(set) var launchAtLoginError = ""
    @Published var hideStarBanner = UserDefaults.standard.bool(forKey: "hideStarBanner") {
        didSet { UserDefaults.standard.set(hideStarBanner, forKey: "hideStarBanner") }
    }
    @Published var language: AppLanguage = L10n.shared.language {
        didSet {
            L10n.shared.language = language
        }
    }
    @Published var showDockIcon = UserDefaults.standard.bool(forKey: "showDockIcon") {
        didSet {
            UserDefaults.standard.set(showDockIcon, forKey: "showDockIcon")
            applyDockIconPolicy(keepWindowFocus: true)
        }
    }
    @Published var windowTheme = AppTheme(
        rawValue: UserDefaults.standard.string(forKey: "windowTheme") ?? ""
    ) ?? .system {
        didSet {
            UserDefaults.standard.set(windowTheme.rawValue, forKey: "windowTheme")
            AboutModalController.shared.updateAppearance(windowTheme)
        }
    }

    func applyDockIconPolicy(keepWindowFocus: Bool) {
        let policy: NSApplication.ActivationPolicy = showDockIcon ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
        if showDockIcon {
            appIcon.applyToApplication(persistBundleIcon: false)
        }
        if keepWindowFocus {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func refreshLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        launchAtLogin = (status == .enabled)
        launchAtLoginRequiresApproval = (status == .requiresApproval)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = ""
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLoginError = enabled
                ? L10n.t("开启开机自启失败，请确认应用位于「应用程序」文件夹中", "Failed to enable Launch at Login. Make sure Skylight.app is in Applications.")
                : L10n.t("关闭开机自启失败", "Failed to disable Launch at Login.")
        }
        refreshLaunchAtLoginStatus()
    }

    func enableNotchRefraction() {
        if #available(macOS 14, *) {
            refractionPermission = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
            refractionRetryToken += 1
        }
    }

    func checkNotchRefractionPermission() {
        refractionPermission = CGPreflightScreenCaptureAccess()
        if refractionPermission { refractionRetryToken += 1 }
    }

    func resetLiquidGlassDefaults() {
        liquidDarkening = Self.defaultLiquidDarkening
        liquidBlur = Self.defaultLiquidBlur
        liquidHalo = Self.defaultLiquidHalo
    }

    private struct PointsCacheKey: Hashable {
        let historyKey: String
        let metric: Int
        let range: HistoryRange
    }

    private struct PointsCacheEntry {
        let revision: Int
        let sampleToken: Date?
        let bucketEpoch: Int64
        let points: [HistoryPoint]
    }

    private let historyStore = HistoryStore()
    private var pointsCache: [PointsCacheKey: PointsCacheEntry] = [:]
    private var configurationVersion = 0
    private var ticker: Timer?

    var hasAnyDataSource: Bool {
        !lanEntries.isEmpty || !cloudAccounts.isEmpty
    }

    var activeLANURL: URL? {
        switch dataSource {
        case .lan(let id):
            return lanEntries.first(where: { $0.id == id })?.url
        case .cloud:
            return nil
        case .auto:
            let sel = selection
            if let matched = lanEntries.first(where: {
                $0.deviceID == sel || ("lan:" + $0.urlString) == sel
            }) {
                return matched.url
            }
            return lanEntries.first?.url
        }
    }

    var activeCloudWebURL: URL {
        switch dataSource {
        case .cloud(let id):
            if let acc = cloudAccounts.first(where: { $0.id == id }) {
                return acc.node.webURL
            }
        case .auto, .lan:
            if let first = cloudAccounts.first {
                return first.node.webURL
            }
        }
        return cloudDraftNode.webURL
    }

    var autoResolvedSourceLabel: String {
        displayed.channel.autoSourceTitle
    }

    var dataSourceButtonTitle: String {
        switch dataSource {
        case .auto:
            return L10n.t("自动（\(autoResolvedSourceLabel)）", "Auto (\(autoResolvedSourceLabel))")
        case .lan(let id):
            if let entry = lanEntries.first(where: { $0.id == id }) {
                return L10n.t("局域网 · \(entry.displayAddress)", "LAN · \(entry.displayAddress)")
            }
            return L10n.t("自动（\(autoResolvedSourceLabel)）", "Auto (\(autoResolvedSourceLabel))")
        case .cloud(let id):
            if let account = cloudAccounts.first(where: { $0.id == id }) {
                return "IoTCloud · \(cloudOptionLabel(for: account))"
            }
            return L10n.t("自动（\(autoResolvedSourceLabel)）", "Auto (\(autoResolvedSourceLabel))")
        }
    }

    func cloudOptionLabel(for account: CloudAccount) -> String {
        let sameNameCount = cloudAccounts.filter { $0.username == account.username }.count
        if sameNameCount > 1 {
            return L10n.t("\(account.username)（\(account.node.badgeTitle)）", "\(account.username) (\(account.node.badgeTitle))")
        }
        return account.username
    }

    var deviceIDs: [String] {
        devices.keys.sorted { lhs, rhs in
            let lhsLan = devices[lhs]?.channel == .lan
            let rhsLan = devices[rhs]?.channel == .lan
            if lhsLan != rhsLan { return lhsLan }
            return lhs < rhs
        }
    }

    var selection: String {
        if let preferred, devices[preferred] != nil { return preferred }
        if let freshLan = deviceIDs.first(where: { devices[$0]?.channel == .lan && devices[$0]?.stale == false }) {
            return freshLan
        }
        return deviceIDs.first { devices[$0]?.stale == false }
            ?? deviceIDs.first ?? ""
    }

    var displayed: DeviceDisplay {
        devices[selection] ?? DeviceDisplay(name: "", detail: cloudStatus.isEmpty ? L10n.t("等待设备读数", "Waiting for readings") : cloudStatus)
    }

    init() {
        let defaults = UserDefaults.standard
        let savedUsername = (defaults.string(forKey: Self.lastCloudUsernameKey)
            ?? defaults.string(forKey: "cloudUsername") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        defaultCloudUsername = savedUsername.isEmpty ? Self.fallbackDefaultUsername : savedUsername

        if let data = defaults.data(forKey: Self.lanEndpointsKey),
           let decoded = try? JSONDecoder().decode([LANEndpoint].self, from: data) {
            lanEntries = decoded
        } else if let legacy = defaults.string(forKey: "sensorURL"),
                  let url = server(legacy) {
            let legacyID = deviceID(defaults.string(forKey: "localSensorID")
                                    ?? defaults.string(forKey: "cloudDeviceID"))
            lanEntries = [LANEndpoint(urlString: url.absoluteString, deviceID: legacyID)]
            persistLANEntries()
        }

        cloudAccounts = CloudSessionStore.initialAccounts

        if let dsData = defaults.data(forKey: Self.dataSourceKey),
           let decodedDS = try? JSONDecoder().decode(DataSourceChoice.self, from: dsData) {
            dataSource = decodedDS
        }
        validateDataSource()

        let saved = defaults.integer(forKey: "refreshInterval")
        if customRefreshMode {
            let val = max(1, Int(customRefreshText) ?? 15)
            refreshInterval = min(30 * 86400, val * customRefreshUnit.multiplier)
        } else if refreshPresets.contains(saved) {
            refreshInterval = saved
        } else if saved > 0 {
            customRefreshMode = true
            customRefreshUnit = .seconds
            customRefreshText = String(saved)
            refreshInterval = saved
        }
        scheduleRefresh()
        Task { await refresh() }
    }

    private func persistLANEntries() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(lanEntries) {
            defaults.set(data, forKey: Self.lanEndpointsKey)
        }
        if let first = lanEntries.first {
            defaults.set(first.urlString, forKey: "sensorURL")
        } else {
            defaults.removeObject(forKey: "sensorURL")
        }
    }

    private func persistDataSource() {
        if let data = try? JSONEncoder().encode(dataSource) {
            UserDefaults.standard.set(data, forKey: Self.dataSourceKey)
        }
    }

    private func validateDataSource() {
        switch dataSource {
        case .auto:
            break
        case .lan(let id):
            if !lanEntries.contains(where: { $0.id == id }) {
                dataSource = .auto
                persistDataSource()
            }
        case .cloud(let id):
            if !cloudAccounts.contains(where: { $0.id == id }) {
                dataSource = .auto
                persistDataSource()
            }
        }
    }

    func selectDataSource(_ choice: DataSourceChoice) {
        guard hasAnyDataSource else { return }
        guard choice != dataSource else { return }
        dataSource = choice
        persistDataSource()
        configurationVersion += 1
        devices = [:]
        cloudStatus = ""
        Task { await refresh() }
    }

    private func scheduleRefresh() {
        ticker?.invalidate()
        let timer = Timer(timeInterval: Double(refreshInterval), repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        timer.tolerance = min(5, max(0.5, Double(refreshInterval) * 0.05))
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    var refreshPickerSelection: Int {
        customRefreshMode ? customRefreshTag : (refreshPresets.contains(refreshInterval) ? refreshInterval : customRefreshTag)
    }

    func selectRefreshOption(_ tag: Int) {
        if tag == customRefreshTag {
            if !customRefreshMode {
                customRefreshMode = true
            } else {
                applyCustomRefresh()
            }
        } else if refreshPresets.contains(tag) {
            if customRefreshMode { customRefreshMode = false }
            guard tag != refreshInterval else { return }
            refreshInterval = tag
            UserDefaults.standard.set(tag, forKey: "refreshInterval")
            scheduleRefresh()
        }
    }

    private func applyCustomRefresh() {
        guard let raw = Int(customRefreshText), raw > 0 else { return }
        let clampedVal = min(3650, raw)
        let seconds = min(30 * 86400, max(1, clampedVal * customRefreshUnit.multiplier))
        guard seconds != refreshInterval else { return }
        refreshInterval = seconds
        UserDefaults.standard.set(seconds, forKey: "refreshInterval")
        scheduleRefresh()
    }

    func setEditing(_ value: Bool, animated: Bool = true) {
        guard value != editing else { return }
        if value {
            HoverChartController.shared.hideImmediately()
            lanError = ""
            cloudError = ""
            launchAtLoginError = ""
            checkNotchRefractionPermission()
            refreshLaunchAtLoginStatus()
        } else {
            cloudDraftPassword = ""
        }
        if animated {
            withAnimation(.easeInOut(duration: 0.20)) {
                editing = value
            }
        } else {
            editing = value
        }
    }

    func select(_ id: String) {
        guard id.isEmpty || devices[id] != nil else { return }
        preferred = id.isEmpty ? nil : id
        UserDefaults.standard.set(preferred, forKey: "selectedSensor")
    }

    func toggleAddingLAN() {
        if isAddingLAN {
            withAnimation(.easeInOut(duration: 0.18)) {
                isAddingLAN = false
            }
            lanError = ""
        } else {
            lanDraftAddress = ""
            lanError = ""
            withAnimation(.easeInOut(duration: 0.18)) {
                isAddingLAN = true
            }
        }
    }

    func submitLANAddress() {
        guard !lanAddingBusy else { return }
        let input = lanDraftAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty, let url = server(input) else {
            lanError = L10n.t("请检查设备地址", "Please check the device address")
            return
        }
        let normalized = url.absoluteString
        guard !lanEntries.contains(where: { $0.id == normalized }) else {
            lanError = L10n.t("该局域网地址已添加", "This LAN address is already added")
            return
        }
        lanAddingBusy = true
        lanError = ""
        Task {
            let snapshot = await fetch(url)
            lanAddingBusy = false
            guard let snapshot else {
                lanError = L10n.t("无法连接该局域网地址，请检查网络或地址", "Unable to reach this LAN sensor. Check network or address.")
                return
            }
            let endpoint = LANEndpoint(urlString: normalized, deviceID: snapshot.deviceID)
            lanEntries.append(endpoint)
            lanOnline[endpoint.id] = true
            persistLANEntries()
            lanDraftAddress = ""
            lanError = ""
            withAnimation(.easeInOut(duration: 0.18)) {
                isAddingLAN = false
            }
            configurationVersion += 1
            await refresh(prefetchedLAN: [endpoint.id: snapshot])
        }
    }

    func removeLANEndpoint(_ id: String) {
        lanEntries.removeAll { $0.id == id }
        lanOnline.removeValue(forKey: id)
        persistLANEntries()
        if dataSource == .lan(id) {
            dataSource = .auto
            persistDataSource()
        }
        configurationVersion += 1
        if !hasAnyDataSource {
            devices = [:]
            preferred = nil
            UserDefaults.standard.removeObject(forKey: "selectedSensor")
            cloudStatus = ""
        } else {
            devices = [:]
            Task { await refresh() }
        }
    }

    func toggleAddingCloud() {
        if isAddingCloud {
            withAnimation(.easeInOut(duration: 0.18)) {
                isAddingCloud = false
            }
            cloudDraftPassword = ""
            cloudError = ""
        } else {
            cloudDraftUsername = ""
            cloudUsingDefaultUsername = true
            cloudDraftPassword = ""
            cloudError = ""
            withAnimation(.easeInOut(duration: 0.18)) {
                isAddingCloud = true
            }
        }
    }

    func submitCloudAccount() {
        guard !cloudAddingBusy else { return }
        let rawUsername = (cloudUsingDefaultUsername && cloudDraftUsername.isEmpty)
            ? defaultCloudUsername
            : cloudDraftUsername
        let username = rawUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty else {
            cloudError = L10n.t("请输入 MQTT 用户名", "Please enter MQTT username")
            return
        }
        guard !cloudDraftPassword.isEmpty else {
            cloudError = L10n.t("请输入 MQTT 密码", "Please enter MQTT password")
            return
        }
        guard username.utf8.count <= 256, cloudDraftPassword.utf8.count <= 1024 else {
            cloudError = L10n.t("MQTT 用户名或密码过长", "MQTT username or password is too long")
            return
        }
        let account = CloudAccount(username: username, node: cloudDraftNode)
        guard !cloudAccounts.contains(where: { $0.id == account.id }) else {
            cloudError = L10n.t("该节点下已添加此账号", "This account is already added on this node")
            return
        }
        let password = cloudDraftPassword
        cloudAddingBusy = true
        cloudError = ""
        Task {
            do {
                let discovered = try await cloudDevices(account, password: password)
                cloudAddingBusy = false
                CloudSessionStore.setPassword(password, for: account.id)
                cloudAccounts.append(account)
                cloudOnline[account.id] = true
                defaultCloudUsername = account.username
                UserDefaults.standard.set(account.username, forKey: Self.lastCloudUsernameKey)
                UserDefaults.standard.set(account.username, forKey: "cloudUsername")
                cloudDraftUsername = ""
                cloudDraftPassword = ""
                cloudUsingDefaultUsername = true
                cloudError = ""
                withAnimation(.easeInOut(duration: 0.18)) {
                    isAddingCloud = false
                }
                configurationVersion += 1
                await refresh(prefetchedCloud: [account.id: discovered])
            } catch let failure as CloudFailure {
                cloudAddingBusy = false
                cloudError = failure.label
            } catch {
                cloudAddingBusy = false
                cloudError = L10n.t("IoTCloud · 连接失败", "IoTCloud · Connection failed")
            }
        }
    }

    func removeCloudAccount(_ id: String) {
        cloudAccounts.removeAll { $0.id == id }
        CloudSessionStore.removePassword(for: id)
        cloudOnline.removeValue(forKey: id)
        if dataSource == .cloud(id) {
            dataSource = .auto
            persistDataSource()
        }
        configurationVersion += 1
        if !hasAnyDataSource {
            devices = [:]
            preferred = nil
            UserDefaults.standard.removeObject(forKey: "selectedSensor")
            cloudStatus = ""
        } else {
            devices = [:]
            Task { await refresh() }
        }
    }

    var currentHistoryKey: String {
        historyKey(selection)
    }

    private func historyKey(_ id: String) -> String {
        id
    }

    func points(for target: MetricDetailTarget, range: HistoryRange) -> [HistoryPoint] {
        let now = Date()
        let bucketEpoch = Int64(now.timeIntervalSince1970) / 60
        let recentSamples = historyKey(target.device) == target.historyKey
            ? devices[target.device]?.history[target.metric].samples
            : nil
        let sampleToken = recentSamples?.last?.id
        let cacheKey = PointsCacheKey(historyKey: target.historyKey, metric: target.metric, range: range)

        if let hit = pointsCache[cacheKey],
           hit.revision == historyRevision,
           hit.sampleToken == sampleToken,
           hit.bucketEpoch == bucketEpoch {
            return hit.points
        }

        let stored = historyStore?.points(device: target.historyKey, metric: target.metric, range: range, now: now) ?? []
        let resolved: [HistoryPoint]
        if let recent = recentSamples, let first = recent.first {
            if range == .day {
                let duration = range.duration ?? 86_400
                let live = recent.filter { now.timeIntervalSince($0.id) <= duration }.map {
                    HistoryPoint(id: $0.id, average: $0.value, minimum: $0.value, maximum: $0.value, count: 1)
                }
                let bucketStart = Date(timeIntervalSince1970: floor(first.id.timeIntervalSince1970 / 300) * 300)
                resolved = stored.filter { $0.id < bucketStart } + live
            } else if range == .all && stored.isEmpty {
                resolved = recent.map {
                    HistoryPoint(id: $0.id, average: $0.value, minimum: $0.value, maximum: $0.value, count: 1)
                }
            } else {
                resolved = stored
            }
        } else {
            resolved = stored
        }

        if pointsCache.count > 96 {
            pointsCache.removeAll(keepingCapacity: true)
        }
        pointsCache[cacheKey] = PointsCacheEntry(
            revision: historyRevision,
            sampleToken: sampleToken,
            bucketEpoch: bucketEpoch,
            points: resolved
        )
        return resolved
    }

    func showDetail(_ metric: Int) {
        let id = selection
        guard !id.isEmpty else { return }
        withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
            detail = MetricDetailTarget(device: id, historyKey: historyKey(id), metric: metric)
        }
    }

    func refresh(
        prefetchedLAN: [String: LocalSnapshot] = [:],
        prefetchedCloud: [String: [String: CloudDevice]] = [:]
    ) async {
        guard !busy else { return }
        validateDataSource()
        guard hasAnyDataSource else {
            devices = [:]
            cloudStatus = ""
            return
        }
        let version = configurationVersion
        let activeMode = dataSource

        let targetLANs: [LANEndpoint]
        let targetClouds: [CloudAccount]
        switch activeMode {
        case .auto:
            targetLANs = lanEntries
            targetClouds = cloudAccounts
        case .lan(let id):
            targetLANs = lanEntries.filter { $0.id == id }
            targetClouds = []
        case .cloud(let id):
            targetLANs = []
            targetClouds = cloudAccounts.filter { $0.id == id }
        }

        let cloudCreds: [(CloudAccount, String?)] = targetClouds.map {
            ($0, CloudSessionStore.password(for: $0.id))
        }

        busy = true

        async let lanResultsTask: [String: LocalSnapshot?] = {
            await withTaskGroup(of: (String, LocalSnapshot?).self) { group in
                for endpoint in targetLANs {
                    if let cached = prefetchedLAN[endpoint.id] {
                        group.addTask { (endpoint.id, cached) }
                    } else if let url = endpoint.url {
                        group.addTask { (endpoint.id, await fetch(url)) }
                    } else {
                        group.addTask { (endpoint.id, nil) }
                    }
                }
                var results: [String: LocalSnapshot?] = [:]
                for await (id, snap) in group {
                    results[id] = snap
                }
                return results
            }
        }()

        async let cloudResultsTask: [String: Result<[String: CloudDevice], Error>] = {
            await withTaskGroup(of: (String, Result<[String: CloudDevice], Error>).self) { group in
                for (account, password) in cloudCreds {
                    if let cached = prefetchedCloud[account.id] {
                        group.addTask { (account.id, .success(cached)) }
                    } else if let password, !password.isEmpty {
                        group.addTask {
                            do {
                                return (account.id, .success(try await cloudDevices(account, password: password)))
                            } catch {
                                return (account.id, .failure(error))
                            }
                        }
                    } else {
                        group.addTask { (account.id, .failure(CloudFailure.credentials)) }
                    }
                }
                var results: [String: Result<[String: CloudDevice], Error>] = [:]
                for await (id, res) in group {
                    results[id] = res
                }
                return results
            }
        }()

        let lanResults = await lanResultsTask
        let cloudResults = await cloudResultsTask
        busy = false

        guard version == configurationVersion else {
            await refresh()
            return
        }

        var lanChanged = false
        for idx in lanEntries.indices {
            let epID = lanEntries[idx].id
            if let snapOptional = lanResults[epID] {
                if let snap = snapOptional {
                    lanOnline[epID] = true
                    if let identity = snap.deviceID, lanEntries[idx].deviceID != identity {
                        lanEntries[idx].deviceID = identity
                        lanChanged = true
                    }
                } else {
                    lanOnline[epID] = false
                }
            }
        }
        if lanChanged {
            persistLANEntries()
        }

        var combinedCloud: [String: CloudDevice] = [:]
        var cloudErrors: [String] = []
        var anyCloudSucceeded = false
        for account in targetClouds {
            guard let result = cloudResults[account.id] else { continue }
            switch result {
            case .success(let list):
                anyCloudSucceeded = true
                cloudOnline[account.id] = true
                for (devID, dev) in list {
                    if let existing = combinedCloud[devID] {
                        if !existing.fresh && dev.fresh {
                            combinedCloud[devID] = dev
                        }
                    } else {
                        combinedCloud[devID] = dev
                    }
                }
            case .failure(let err):
                cloudOnline[account.id] = false
                let label = (err as? CloudFailure)?.label ?? L10n.t("IoTCloud · 连接失败", "IoTCloud · Connection failed")
                cloudErrors.append(label)
            }
        }

        let cloudError = (!anyCloudSucceeded && !cloudErrors.isEmpty) ? cloudErrors.first : nil

        // Identify which device keys have fresh LAN readings
        var lanByKey: [String: (endpoint: LANEndpoint, snapshot: LocalSnapshot?)] = [:]
        var freshLANKeys = Set<String>()
        for endpoint in targetLANs {
            let currentEndpoint = lanEntries.first(where: { $0.id == endpoint.id }) ?? endpoint
            let snap = lanResults[endpoint.id] ?? nil
            let key = currentEndpoint.deviceID ?? ("lan:" + currentEndpoint.urlString)
            let hasReadings = snap?.readings.contains { $0.number != nil } == true
            if hasReadings { freshLANKeys.insert(key) }
            if lanByKey[key] == nil || hasReadings {
                lanByKey[key] = (currentEndpoint, snap)
            }
        }

        var recorded: [String: [Reading]] = [:]
        let sampleTime = Date()
        var updated: [String: DeviceDisplay] = (cloudError == nil) ? [:] : devices

        let nameCounts = Dictionary(grouping: combinedCloud.values, by: \.name).mapValues(\.count)
        for (id, cloud) in combinedCloud {
            let suffix = " · " + id.suffix(6).uppercased()
            let name = cloud.name.isEmpty ? "DAIKIN" + suffix
                : cloud.name + (nameCounts[cloud.name, default: 0] > 1 ? suffix : "")
            var display = devices[id] ?? DeviceDisplay(name: name)
            display.name = name
            if !freshLANKeys.contains(id) {
                if cloud.fresh, let readings = cloud.readings { recorded[historyKey(id)] = readings }
                display.update(
                    cloud.readings,
                    source: "IoTCloud",
                    fresh: cloud.fresh,
                    unavailable: cloud.subscriptionDenied ? L10n.t("IoTCloud · 无权订阅读数", "IoTCloud · Subscription denied")
                        : cloud.online == false ? L10n.t("IoTCloud · 设备离线", "IoTCloud · Device offline") : L10n.t("IoTCloud · 暂无新读数", "IoTCloud · No recent readings"),
                    interval: refreshInterval,
                    now: sampleTime,
                    isLAN: false
                )
            }
            updated[id] = display
        }

        if let cloudError {
            for id in updated.keys where !freshLANKeys.contains(id) && lanByKey[id] == nil {
                updated[id]?.update(nil, source: "IoTCloud", fresh: false, unavailable: cloudError,
                                    interval: refreshInterval, now: sampleTime, isLAN: false)
            }
        }

        for (key, pair) in lanByKey {
            let endpoint = pair.endpoint
            let snap = pair.snapshot
            let hasReadings = snap?.readings.contains { $0.number != nil } == true
            let alreadyFreshFromCloud = updated[key]?.stale == false
            if hasReadings || !alreadyFreshFromCloud {
                let fallbackName = key.hasPrefix("lan:")
                    ? L10n.t("局域网 · ", "LAN · ") + endpoint.displayAddress
                    : "DAIKIN · " + key.suffix(6).uppercased()
                var display = updated[key] ?? devices[key] ?? DeviceDisplay(name: fallbackName)
                display.update(
                    snap?.readings,
                    source: L10n.t("局域网", "LAN"),
                    fresh: snap != nil,
                    unavailable: L10n.t("局域网 · 无法连接", "LAN · Unreachable"),
                    interval: refreshInterval,
                    now: sampleTime,
                    isLAN: true
                )
                updated[key] = display
            }
            if let snap, hasReadings {
                recorded[historyKey(key)] = snap.readings
            }
        }

        if !recorded.isEmpty {
            historyStore?.record(recorded, at: sampleTime)
            historyRevision += 1
        }

        devices = updated
        if let firstLAN = targetLANs.first,
           let resolvedID = lanEntries.first(where: { $0.id == firstLAN.id })?.deviceID,
           preferred == "lan:" + firstLAN.urlString {
            select(resolvedID)
        }
        cloudStatus = cloudError ?? (!targetClouds.isEmpty && combinedCloud.isEmpty ? L10n.t("IoTCloud · 未发现大金设备", "IoTCloud · No Daikin devices found") : "")
    }
}

private enum MetricTone {
    case good, caution, high

    var color: Color {
        switch self {
        case .good: return Color(red: 0.19, green: 0.56, blue: 0.44)
        case .caution: return Color(red: 0.72, green: 0.44, blue: 0.15)
        case .high: return Color(red: 0.76, green: 0.31, blue: 0.32)
        }
    }
}

private struct MetricBand: Identifiable {
    let id: Double
    let zh: String
    let en: String
    let tone: MetricTone

    var label: String {
        L10n.t(zh, en)
    }

    init(_ limit: Double, _ zh: String, _ en: String, _ tone: MetricTone) {
        id = limit
        self.zh = zh
        self.en = en
        self.tone = tone
    }
}

private struct MetricScale {
    let maximum: Double
    let bands: [MetricBand]

    func band(for value: Double) -> MetricBand? {
        bands.first { value <= $0.id }
    }

    func fraction(_ value: Double) -> Double {
        min(1, max(0, value / maximum))
    }
}

private let metricOrder = [1, 2, 0, 3, 4, 5]
private let metricScales: [MetricScale] = [
    .init(maximum: 2500, bands: [
        .init(1000, "舒适", "Good", .good),
        .init(1500, "偏高", "Elevated", .caution),
        .init(.infinity, "建议通风", "Ventilate", .high)
    ]),
    .init(maximum: 250, bands: [
        .init(35, "优", "Great", .good),
        .init(60, "良", "Good", .good),
        .init(115, "轻度", "Light", .caution),
        .init(150, "中度", "Moderate", .caution),
        .init(250, "重度", "Heavy", .high),
        .init(.infinity, "严重", "Severe", .high)
    ]),
    .init(maximum: 420, bands: [
        .init(50, "优", "Great", .good),
        .init(120, "良", "Good", .good),
        .init(250, "轻度", "Light", .caution),
        .init(350, "中度", "Moderate", .caution),
        .init(420, "重度", "Heavy", .high),
        .init(.infinity, "严重", "Severe", .high)
    ]),
    .init(maximum: 40, bands: [
        .init(18, "偏凉", "Cool", .caution),
        .init(26, "舒适", "Good", .good),
        .init(.infinity, "偏热", "Warm", .caution)
    ]),
    .init(maximum: 100, bands: [
        .init(40, "偏干", "Dry", .caution),
        .init(60, "舒适", "Good", .good),
        .init(.infinity, "偏湿", "Humid", .caution)
    ]),
    .init(maximum: 1000, bands: [
        .init(300, "参考内", "Normal", .good),
        .init(.infinity, "建议通风", "Ventilate", .caution)
    ])
]

func metricToneColor(index: Int, value: Double) -> Color? {
    guard metricScales.indices.contains(index) else { return nil }
    return metricScales[index].band(for: value)?.tone.color
}

struct GlassCardSurface: ViewModifier {
    let cornerRadius: CGFloat
    var highlighted = false
    var useGlass = true
    var enabled = true

    func body(content: Content) -> some View {
        if !enabled {
            content
        } else {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            if #available(macOS 26.0, *), useGlass {
                content
                    .background {
                        if highlighted {
                            shape.fill(Color.accentColor.opacity(0.08))
                        } else {
                            shape.fill(Color.primary.opacity(0.015))
                        }
                    }
                    .glassEffect(.regular, in: shape)
                    .overlay {
                        if highlighted {
                            shape.strokeBorder(Color.accentColor.opacity(0.35), lineWidth: 1)
                        }
                    }
            } else {
                content
                    .background {
                        shape.fill(
                            highlighted
                                ? Color.accentColor.opacity(0.10)
                                : Color.primary.opacity(0.04)
                        )
                    }
                    .overlay {
                        shape.strokeBorder(
                            highlighted ? Color.accentColor.opacity(0.32) : Color.primary.opacity(0.08),
                            lineWidth: 1
                        )
                    }
            }
        }
    }
}

extension View {
    func glassCardSurface(cornerRadius: CGFloat, highlighted: Bool = false, useGlass: Bool = true) -> some View {
        modifier(GlassCardSurface(cornerRadius: cornerRadius, highlighted: highlighted, useGlass: useGlass))
    }
}

private struct MetricCard: View {
    @ObservedObject var meter: Meter
    let index: Int
    let display: DeviceDisplay
    let expanded: Bool
    var isHoverHighlighted = false

    private var reading: Reading { display.readings[index] }
    private var history: [Sample] { display.history[index].samples }
    private var scale: MetricScale { metricScales[index] }
    private var grade: MetricBand? {
        guard !display.stale, let value = reading.number else { return nil }
        return scale.band(for: value)
    }
    private var tint: Color { grade?.tone.color ?? Color(red: 0.22, green: 0.76, blue: 0.56) }
    private var recentChange: Double? {
        guard expanded, !display.stale, let latest = history.last,
              let earlier = history.last(where: {
                  $0.segment == latest.segment && latest.id.timeIntervalSince($0.id) >= 600
              }), latest.id.timeIntervalSince(earlier.id) <= 660 else { return nil }
        return latest.value - earlier.value
    }

    private func formatted(_ value: Double) -> String {
        String(format: index == 3 || index == 4 ? "%.1f" : "%.0f", value)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: expanded ? 12 : 7) {
            HStack(spacing: 5) {
                Text(expanded && index == 0 ? L10n.t("二氧化碳 CO₂", "Carbon Dioxide CO₂") : titles[index])
                    .font(expanded ? .subheadline.weight(.semibold) : .caption.weight(.semibold))
                if expanded { Spacer(minLength: 0) }
                if let grade {
                    Text(grade.label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(tint.opacity(0.11), in: Capsule())
                }
                if !expanded { Spacer(minLength: 0) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                let parts = reading.text.split(separator: " ", maxSplits: 1)
                Text(parts.first.map(String.init) ?? "—")
                    .font(.system(size: expanded ? 35 : 23, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(display.stale ? Color.secondary : Color.primary)
                if parts.count == 2 {
                    Text(String(parts[1]))
                        .font(expanded ? .callout : .caption)
                        .foregroundStyle(.secondary)
                }
                if let change = recentChange {
                    Spacer(minLength: 3)
                    Text((change > 0 ? "+" : "") + formatted(change) + L10n.t(" / 10 分钟", " / 10m"))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            referenceScale
            if expanded {
                Divider().opacity(0.55)
                trend
            }
        }
        .padding(expanded ? 17 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if expanded {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
            }
        }
        .overlay {
            if expanded {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            }
        }
        .modifier(
            GlassCardSurface(
                cornerRadius: 13,
                highlighted: isHoverHighlighted,
                useGlass: !expanded && meter.popoverBackground == .liquid,
                enabled: !expanded
            )
        )
        .overlay {
            if !expanded {
                CardWindowHoverTracker(metricIndex: index, meter: meter)
                    .allowsHitTesting(false)
            }
        }
    }

    private var referenceScale: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                ForEach(scale.bands.indices, id: \.self) { offset in
                    let band = scale.bands[offset]
                    let start = offset == 0 ? 0 : scale.fraction(scale.bands[offset - 1].id)
                    let end = scale.fraction(band.id)
                    if end > start {
                        Capsule()
                            .fill(band.tone.color.opacity(display.stale ? 0.22 : 0.56))
                            .frame(width: max(0, width * (end - start) - 2), height: expanded ? 6 : 4)
                            .offset(x: width * start)
                    }
                }
                if let value = reading.number, !display.stale {
                    Capsule()
                        .fill(Color.primary)
                        .frame(width: 3, height: expanded ? 14 : 10)
                        .offset(x: max(0, width - 3) * scale.fraction(value))
                }
            }
            .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(height: expanded ? 14 : 10)
        .accessibilityHidden(true)
    }

    private var trend: some View {
        let range = meter.overviewRange
        let points = meter.points(
            for: MetricDetailTarget(device: meter.selection, historyKey: meter.currentHistoryKey, metric: index),
            range: range
        )
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(range.localizedTitle).font(.caption)
                Spacer(minLength: 0)
                if let low = points.map(\.minimum).min(), let high = points.map(\.maximum).max() {
                    Text("\(formatted(low))–\(formatted(high)) \(units[index])")
                        .font(.caption2.monospacedDigit())
                        .lineLimit(1)
                }
            }
            .foregroundStyle(.secondary)
            if points.isEmpty {
                Text(L10n.t("等待读数", "Waiting"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 88)
            } else {
                AreaGradientTrendChart(
                    points: points,
                    metricIndex: index,
                    range: range,
                    accent: tint,
                    compact: true,
                    interactive: false
                )
                .frame(height: 88)
                .accessibilityLabel("\(titles[index])\(range.rawValue)走势")
            }
        }
    }
}

private struct LiquidSliderRow: View {
    let title: String
    @Binding var value: Double
    let defaultValue: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.caption)
                Spacer()
                Text("\(Int((value * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if #available(macOS 26.0, *) {
                let firstMid = min(0.5, defaultValue)
                let secondMid = max(0.5, defaultValue)
                Slider(value: $value, in: 0...1) {
                    EmptyView()
                } ticks: {
                    SliderTick(0.0)
                    SliderTick(firstMid)
                    SliderTick(secondMid)
                    SliderTick(1.0)
                }
                .tint(.accentColor)
            } else {
                Slider(value: $value, in: 0...1)
            }
        }
    }
}

struct LiquidGlassSegmentItem<Option: Hashable> {
    let title: String
    let value: Option
}

enum NativeSegmentedRoleKind {
    case tabs
    case valueSelection
}

struct LiquidGlassSegmentedBar<Option: Hashable>: NSViewRepresentable {
    let items: [LiquidGlassSegmentItem<Option>]
    @Binding var selection: Option
    var controlSize: NSControl.ControlSize = .large
    var distribution: NSSegmentedControl.Distribution = .fillEqually
    var roleKind: NativeSegmentedRoleKind = .tabs

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl(
            labels: items.map(\.title),
            trackingMode: .selectOne,
            target: context.coordinator,
            action: #selector(Coordinator.changed(_:))
        )
        control.controlSize = controlSize
        control.segmentDistribution = distribution
        if #available(macOS 26.0, *) {
            control.borderShape = .capsule
        }
        if #available(macOS 27.0, *) {
            control.role = (roleKind == .tabs) ? .tabs : .valueSelection
        }
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if let idx = items.firstIndex(where: { $0.value == selection }) {
            control.selectedSegment = idx
        }
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self
        if control.segmentCount != items.count {
            control.segmentCount = items.count
        }
        for (index, item) in items.enumerated() {
            if control.label(forSegment: index) != item.title {
                control.setLabel(item.title, forSegment: index)
            }
        }
        if control.controlSize != controlSize {
            control.controlSize = controlSize
        }
        if control.segmentDistribution != distribution {
            control.segmentDistribution = distribution
        }
        if let idx = items.firstIndex(where: { $0.value == selection }),
           control.selectedSegment != idx {
            control.selectedSegment = idx
        }
    }

    final class Coordinator: NSObject {
        var parent: LiquidGlassSegmentedBar

        init(parent: LiquidGlassSegmentedBar) {
            self.parent = parent
        }

        @MainActor @objc func changed(_ sender: NSSegmentedControl) {
            let idx = sender.selectedSegment
            guard parent.items.indices.contains(idx) else { return }
            let newValue = parent.items[idx].value
            if parent.selection != newValue {
                parent.selection = newValue
            }
        }
    }
}

struct LiquidGlassMenuDropdown<MenuItems: View>: View {
    let title: String
    var statusDotColor: Color? = nil
    var fontSize: CGFloat = 12
    var minWidth: CGFloat? = nil
    var maxWidth: CGFloat? = nil
    var horizontalPadding: CGFloat = 9
    var verticalPadding: CGFloat = 3.5
    @ViewBuilder let menuItems: () -> MenuItems

    var body: some View {
        let menuView = Menu {
            menuItems()
        } label: {
            HStack(spacing: 7) {
                if let dot = statusDotColor {
                    Circle()
                        .fill(dot)
                        .frame(width: 7, height: 7)
                }
                Text(title)
                    .font(.system(size: fontSize, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(minWidth: minWidth, maxWidth: maxWidth, alignment: .leading)
        }
        .menuIndicator(.hidden)

        if #available(macOS 26.0, *) {
            menuView
                .menuStyle(.button)
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .fixedSize(horizontal: maxWidth == nil, vertical: false)
        } else if #available(macOS 14.0, *) {
            menuView
                .menuStyle(.button)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .fixedSize(horizontal: maxWidth == nil, vertical: false)
        } else {
            menuView
                .menuStyle(.button)
                .buttonStyle(.bordered)
                .fixedSize(horizontal: maxWidth == nil, vertical: false)
        }
    }
}

private struct ModeGlassSwitcher: View {
    @ObservedObject var meter: Meter

    var body: some View {
        let _ = meter.language
        let binding = Binding(
            get: { meter.editing },
            set: { meter.setEditing($0) }
        )
        LiquidGlassSegmentedBar(
            items: [
                .init(title: L10n.t("空气数据", "Air Data"), value: false),
                .init(title: L10n.t("设置", "Settings"), value: true)
            ],
            selection: binding,
            controlSize: .large,
            distribution: .fillEqually,
            roleKind: .tabs
        )
        .frame(width: 162, height: 28)
    }
}

@MainActor
private final class HoverFlagModel: ObservableObject {
    @Published var hovering = false
}

private struct CircularGlassIconButton: View {
    let symbol: String
    let helpText: String
    var disabled = false
    let action: () -> Void
    @StateObject private var hoverState = HoverFlagModel()

    var body: some View {
        coreButton
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.14)) {
                    hoverState.hovering = hovering
                }
            }
            .overlay(alignment: .trailing) {
                if hoverState.hovering {
                    Text(helpText)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
                        .fixedSize()
                        .padding(.trailing, 36)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.94, anchor: .trailing)))
                }
            }
            .zIndex(hoverState.hovering ? 20 : 0)
    }

    @ViewBuilder
    private var coreButton: some View {
        if #available(macOS 26.0, *) {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .disabled(disabled)
            .help(helpText)
        } else if #available(macOS 14.0, *) {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.circle)
            .disabled(disabled)
            .help(helpText)
        } else {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.bordered)
            .clipShape(Circle())
            .disabled(disabled)
            .help(helpText)
        }
    }
}

private struct QuitPillButton: View {
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let _ = l10n.language
        let label = HStack(spacing: 6) {
            Image(systemName: "power")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            Text(L10n.t("退出", "Quit"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary.opacity(0.88))
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)

        if #available(macOS 26.0, *) {
            Button {
                NSApp.terminate(nil)
            } label: {
                label
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.capsule)
        } else if #available(macOS 14.0, *) {
            Button {
                NSApp.terminate(nil)
            } label: {
                label
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
        } else {
            Button {
                NSApp.terminate(nil)
            } label: {
                label
            }
            .buttonStyle(.bordered)
            .clipShape(Capsule())
        }
    }
}

private struct SubtleExternalLinkButton: View {
    let title: String
    let url: URL
    var showArrow = true
    @StateObject private var hoverState = HoverFlagModel()

    var body: some View {
        Button {
            NSWorkspace.shared.open(url)
        } label: {
            HStack(spacing: 3) {
                Text(title)
                if showArrow {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.5, weight: .semibold))
                }
            }
            .font(.caption)
            .foregroundStyle(hoverState.hovering ? Color.primary.opacity(0.85) : Color.secondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(Color.primary.opacity(hoverState.hovering ? 0.07 : 0.0))
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hoverState.hovering = hovering
            }
        }
        .help(url.absoluteString)
    }
}

private struct IoTCloudStatusRow: View {
    let statusText: String
    var url: URL = CloudNode.china.webURL
    @StateObject private var hoverState = HoverFlagModel()

    private var suffixText: String {
        if statusText.hasPrefix("IoTCloud") {
            return String(statusText.dropFirst("IoTCloud".count))
        }
        return statusText.isEmpty ? "" : " · " + statusText
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                NSWorkspace.shared.open(url)
            } label: {
                HStack(spacing: 2.5) {
                    Text("IoTCloud")
                        .underline(hoverState.hovering)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 8.5, weight: .semibold))
                }
                .foregroundStyle(hoverState.hovering ? Color.primary.opacity(0.85) : Color.secondary)
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    hoverState.hovering = hovering
                }
            }
            .help(L10n.t("打开 IoTCloud 网页 (\(url.absoluteString))", "Open IoTCloud (\(url.absoluteString))"))

            if !suffixText.isEmpty {
                Text(suffixText)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .font(.caption)
    }
}

private struct TrafficLightCloseCircleButton: View {
    let action: () -> Void
    @StateObject private var hoverState = HoverFlagModel()

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Color(red: 1.0, green: 0.373, blue: 0.341))
                    .frame(width: 20, height: 20)
                Circle()
                    .strokeBorder(Color.black.opacity(0.14), lineWidth: 0.5)
                    .frame(width: 20, height: 20)
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Color.black.opacity(hoverState.hovering ? 0.72 : 0.48))
            }
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hoverState.hovering = hovering
            }
        }
        .help(L10n.t("关闭", "Close"))
    }
}

private struct SensorGlassSelector: View {
    @ObservedObject var meter: Meter
    let expanded: Bool

    private var currentTitle: String {
        let display = meter.displayed
        if let preferred = meter.preferred, let chosen = meter.devices[preferred] {
            return chosen.name.isEmpty ? preferred : chosen.name
        }
        if !display.name.isEmpty {
            return L10n.t("自动选择 · ", "Auto · ") + display.name
        }
        return L10n.t("自动选择", "Auto")
    }

    private var statusColor: Color {
        meter.displayed.channel == .offline
            ? Color(red: 0.92, green: 0.34, blue: 0.33)
            : Color(red: 0.22, green: 0.78, blue: 0.45)
    }

    var body: some View {
        let _ = meter.language
        LiquidGlassMenuDropdown(
            title: currentTitle,
            statusDotColor: statusColor,
            fontSize: expanded ? 13 : 12,
            minWidth: expanded ? 210 : 176,
            horizontalPadding: expanded ? 10 : 8,
            verticalPadding: expanded ? 4 : 3
        ) {
            Button {
                meter.select("")
            } label: {
                let autoLabel = L10n.t("自动选择", "Auto")
                if meter.preferred == nil {
                    Label(autoLabel, systemImage: "checkmark")
                } else {
                    Text(autoLabel)
                }
            }
            if !meter.deviceIDs.isEmpty {
                Divider()
                ForEach(meter.deviceIDs, id: \.self) { id in
                    let title = meter.devices[id]?.name ?? id
                    Button {
                        meter.select(id)
                    } label: {
                        if meter.preferred == id {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
            }
        }
    }
}

private struct AdaptivePrimaryButton: View {
    let title: String
    var loading = false
    var compact = false
    let action: () -> Void

    var body: some View {
        let content = HStack(spacing: 5) {
            if loading {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.75)
                    .frame(width: 12, height: 12)
            }
            Text(title)
                .font(compact ? .system(size: 12, weight: .medium) : .system(size: 13, weight: .medium))
                .lineLimit(1)
        }
        .padding(.horizontal, compact ? 5 : 6)
        .padding(.vertical, compact ? 1.5 : 2)

        if #available(macOS 26.0, *) {
            Button(action: action) { content }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .disabled(loading)
        } else if #available(macOS 14.0, *) {
            Button(action: action) { content }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .disabled(loading)
        } else {
            Button(action: action) { content }
                .buttonStyle(.borderedProminent)
                .clipShape(Capsule())
                .disabled(loading)
        }
    }
}

private struct AdaptiveCompactActionButton: View {
    let title: String
    var disabled = false
    let action: () -> Void

    var body: some View {
        let content = Text(title)
            .font(.system(size: 11.5, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)

        if #available(macOS 26.0, *) {
            Button(action: action) { content }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
                .disabled(disabled)
        } else if #available(macOS 14.0, *) {
            Button(action: action) { content }
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .disabled(disabled)
        } else {
            Button(action: action) { content }
                .buttonStyle(.bordered)
                .clipShape(Capsule())
                .disabled(disabled)
        }
    }
}

private struct ExactRectangleShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path(rect)
    }
}

private struct AboutOutlineButton: View {
    let symbol: String
    let title: String
    let action: () -> Void
    @StateObject private var hoverState = HoverFlagModel()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(.primary.opacity(hoverState.hovering ? 1.0 : 0.86))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        hoverState.hovering
                            ? Color.primary.opacity(0.08)
                            : Color(nsColor: .controlBackgroundColor).opacity(0.75)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.primary.opacity(hoverState.hovering ? 0.22 : 0.14), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hoverState.hovering = hovering
            }
        }
    }
}

private struct ConnectionEntryPill: View {
    let title: String
    var badge: String? = nil
    let online: Bool
    let onDelete: () -> Void
    @StateObject private var deleteHover = HoverFlagModel()

    private var dotColor: Color {
        online
            ? Color(red: 0.22, green: 0.78, blue: 0.45)
            : Color(red: 0.92, green: 0.34, blue: 0.33)
    }

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 8, height: 8)

            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.middle)

            if let badge, !badge.isEmpty {
                Text(badge)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Color.primary.opacity(0.06), in: Capsule())
            }

            Spacer(minLength: 6)

            Button(action: onDelete) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(deleteHover.hovering ? Color.primary : Color.secondary)
                    .frame(width: 18, height: 18)
                    .background(
                        Circle()
                            .fill(Color.primary.opacity(deleteHover.hovering ? 0.12 : 0.0))
                    )
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeOut(duration: 0.12)) {
                    deleteHover.hovering = hovering
                }
            }
            .help(L10n.t("删除", "Remove"))
        }
        .padding(.leading, 11)
        .padding(.trailing, 7)
        .padding(.vertical, 6)
        .background(Color.primary.opacity(0.075), in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5)
        )
    }
}

@MainActor
private final class FocusClearGuard: ObservableObject {
    var allowFocusClear = false
}

private struct CloudUsernameField: View {
    let defaultUsername: String
    @Binding var text: String
    @Binding var usingDefault: Bool
    var disabled: Bool = false
    @FocusState private var isFocused: Bool
    @StateObject private var focusGuard = FocusClearGuard()

    var body: some View {
        ZStack(alignment: .leading) {
            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .disabled(disabled)
                .focused($isFocused)

            if usingDefault && text.isEmpty {
                Text(defaultUsername)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary.opacity(0.72))
                    .lineLimit(1)
                    .padding(.leading, 8)
                    .allowsHitTesting(false)
            }
        }
        .simultaneousGesture(
            TapGesture().onEnded {
                if usingDefault {
                    usingDefault = false
                }
            }
        )
        .onAppear {
            focusGuard.allowFocusClear = false
            if usingDefault && isFocused {
                isFocused = false
            }
            DispatchQueue.main.async { [focusGuard] in
                focusGuard.allowFocusClear = true
            }
        }
        .onChange(of: isFocused) { focused in
            if focused && usingDefault {
                if focusGuard.allowFocusClear {
                    usingDefault = false
                } else {
                    isFocused = false
                }
            }
        }
        .onChange(of: text) { newValue in
            if !newValue.isEmpty && usingDefault {
                usingDefault = false
            }
        }
    }
}

private struct AdaptiveSecondaryButton: View {
    let title: String
    var isCancel = false
    let action: () -> Void

    var body: some View {
        let content = Text(title)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
        if #available(macOS 26.0, *) {
            if isCancel {
                Button(action: action) { content }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .keyboardShortcut(.cancelAction)
            } else {
                Button(action: action) { content }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
            }
        } else if #available(macOS 14.0, *) {
            if isCancel {
                Button(action: action) { content }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .keyboardShortcut(.cancelAction)
            } else {
                Button(action: action) { content }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
            }
        } else {
            if isCancel {
                Button(title, action: action)
                    .buttonStyle(.bordered)
                    .clipShape(Capsule())
                    .keyboardShortcut(.cancelAction)
            } else {
                Button(title, action: action)
                    .buttonStyle(.bordered)
                    .clipShape(Capsule())
            }
        }
    }
}

private struct PopoverGaussianBlurEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = .behindWindow
        view.material = .popover
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private struct PopoverBackgroundSurface: View {
    let style: PopoverBackgroundStyle

    var body: some View {
        switch style {
        case .liquid:
            Color.clear
        case .normal:
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()
        case .blur:
            ZStack {
                PopoverGaussianBlurEffect()
                Color(nsColor: .windowBackgroundColor).opacity(0.42)
            }
            .ignoresSafeArea()
        }
    }
}

private struct SettingsCategoryItemButton: View {
    let category: SettingsCategory
    let isSelected: Bool
    let vertical: Bool
    let action: () -> Void
    @StateObject private var hoverState = HoverFlagModel()

    var body: some View {
        Button(action: action) {
            Text(category.title)
                .font(.system(size: vertical ? 14 : 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(
                    isSelected
                        ? Color.primary
                        : Color.secondary.opacity(hoverState.hovering ? 0.88 : 0.54)
                )
                .padding(.vertical, vertical ? 3 : 2)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                hoverState.hovering = hovering
            }
        }
    }
}

private struct SettingsCategorySelector: View {
    @Binding var selection: SettingsCategory
    let vertical: Bool
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let _ = l10n.language
        if vertical {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(SettingsCategory.allCases) { category in
                    SettingsCategoryItemButton(
                        category: category,
                        isSelected: selection == category,
                        vertical: true
                    ) {
                        withAnimation(.easeOut(duration: 0.16)) {
                            selection = category
                        }
                    }
                }
            }
            .frame(width: 84, alignment: .leading)
        } else {
            HStack(spacing: 22) {
                Spacer(minLength: 0)
                ForEach(SettingsCategory.allCases) { category in
                    SettingsCategoryItemButton(
                        category: category,
                        isSelected: selection == category,
                        vertical: false
                    ) {
                        withAnimation(.easeOut(duration: 0.16)) {
                            selection = category
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }
}

private struct SettingsSwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    var disabled = false

    var body: some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(disabled ? .secondary : .primary)
            Spacer(minLength: 8)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(disabled)
        }
    }
}

private struct AppIconPickerRow: View {
    @Binding var selection: AppIconChoice
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        let _ = l10n.language
        HStack(alignment: .center, spacing: 12) {
            Text(L10n.t("应用图标", "App Icon"))
                .font(.system(size: 13))
            Spacer(minLength: 8)
            HStack(spacing: 12) {
                ForEach(AppIconChoice.allCases) { choice in
                    let isSelected = selection == choice
                    VStack(spacing: 4) {
                        Button {
                            withAnimation(.easeOut(duration: 0.14)) {
                                selection = choice
                            }
                        } label: {
                            Group {
                                if let nsImage = choice.image {
                                    Image(nsImage: nsImage)
                                        .resizable()
                                        .interpolation(.high)
                                        .aspectRatio(contentMode: .fit)
                                } else {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Color.secondary.opacity(0.2))
                                }
                            }
                            .frame(width: 40, height: 40)
                            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(choice.title)

                        Circle()
                            .fill(isSelected ? Color.accentColor : Color.clear)
                            .frame(width: 5, height: 5)
                    }
                }
            }
        }
    }
}

struct Panel: View {
    @ObservedObject var meter: Meter
    var openMainWindow: (() -> Void)? = nil
    var expanded = false
    var chromeMargin: CGFloat = 20
    var bottomMargin: CGFloat = 20
    @ObservedObject private var hoverController = HoverChartController.shared

    private static let openWindowSymbol: String = {
        if NSImage(systemSymbolName: "app.grid.2x2", accessibilityDescription: nil) != nil {
            return "app.grid.2x2"
        }
        return "square.grid.2x2"
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: expanded ? 16 : 12) {
            if !expanded {
                HStack(alignment: .center) {
                    ModeGlassSwitcher(meter: meter)
                    Spacer()
                    if let openMainWindow {
                        CircularGlassIconButton(
                            symbol: Self.openWindowSymbol,
                            helpText: L10n.t("打开大窗口", "Open Window")
                        ) {
                            HoverChartController.shared.hideImmediately()
                            openMainWindow()
                        }
                    }
                }
            }

            if meter.editing {
                settingsContent
            } else {
                readingsContent
            }

            footerSection
        }
        .padding(.horizontal, expanded ? chromeMargin : 16)
        .padding(.top, expanded ? 10 : 14)
        .padding(.bottom, expanded ? bottomMargin : 14)
        .frame(width: expanded ? nil : 348)
        .frame(maxWidth: expanded ? .infinity : nil, alignment: .leading)
        .background {
            if !expanded {
                PopoverBackgroundSurface(style: meter.popoverBackground)
            }
        }
    }

    @ViewBuilder
    private var footerSection: some View {
        let display = meter.displayed
        if expanded {
            HStack(alignment: .bottom) {
                if !meter.editing {
                    VStack(alignment: .leading, spacing: 4) {
                        let cloudLine = (!meter.cloudStatus.isEmpty && meter.cloudStatus != display.detail)
                            ? meter.cloudStatus : ""
                        IoTCloudStatusRow(statusText: cloudLine, url: meter.activeCloudWebURL)
                        if let url = meter.activeLANURL {
                            SubtleExternalLinkButton(title: L10n.t("设备网页", "Device Web"), url: url)
                                .padding(.leading, -6)
                        }
                    }
                }
                Spacer()
                QuitPillButton()
            }
            .padding(.top, 4)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                if !meter.editing {
                    VStack(alignment: .leading, spacing: 4) {
                        if !meter.cloudStatus.isEmpty && meter.cloudStatus != display.detail {
                            IoTCloudStatusRow(statusText: meter.cloudStatus, url: meter.activeCloudWebURL)
                        }
                        HStack(alignment: .center) {
                            Text(display.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer(minLength: 6)
                            if let url = meter.activeLANURL {
                                SubtleExternalLinkButton(title: L10n.t("设备网页", "Device Web"), url: url)
                                    .padding(.trailing, -6)
                            }
                        }
                    }
                }

                Divider().opacity(0.45)

                HStack(alignment: .center) {
                    Text("Skylight")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary.opacity(0.56))
                    Spacer()
                    QuitPillButton()
                }
            }
        }
    }

    private var readingsContent: some View {
        let display = meter.displayed
        return VStack(alignment: .leading, spacing: expanded ? 16 : 10) {
            HStack(alignment: .center, spacing: 12) {
                SensorGlassSelector(meter: meter, expanded: expanded)
                Spacer(minLength: 4)
                if expanded {
                    HistoryRangeSwitcher(selection: $meter.overviewRange, compact: true)
                        .frame(width: 248)
                    Text(display.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                CircularGlassIconButton(
                    symbol: "arrow.clockwise",
                    helpText: L10n.t("刷新", "Refresh"),
                    disabled: meter.busy
                ) {
                    Task { await meter.refresh() }
                }
            }

            let columns = expanded
                ? [GridItem(.adaptive(minimum: 245), spacing: 14, alignment: .top)]
                : [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
            LazyVGrid(columns: columns, alignment: .leading, spacing: expanded ? 14 : 8) {
                ForEach(metricOrder, id: \.self) { index in
                    if expanded {
                        Button { meter.showDetail(index) } label: {
                            MetricCard(meter: meter, index: index, display: display, expanded: true)
                        }
                        .buttonStyle(.plain)
                        .disabled(meter.selection.isEmpty)
                    } else {
                        MetricCard(
                            meter: meter,
                            index: index,
                            display: display,
                            expanded: false,
                            isHoverHighlighted: hoverController.activeMetric == index
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var settingsContent: some View {
        if expanded {
            HStack(alignment: .top, spacing: 32) {
                SettingsCategorySelector(selection: $meter.settingsCategory, vertical: true)
                    .padding(.top, 2)
                activeSettingsPane
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.top, 4)
            .padding(.bottom, 6)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                SettingsCategorySelector(selection: $meter.settingsCategory, vertical: false)
                    .padding(.top, 2)
                activeSettingsPane
            }
        }
    }

    @ViewBuilder
    private var activeSettingsPane: some View {
        switch meter.settingsCategory {
        case .connection:
            connectionSettingsPane
        case .appearance:
            appearanceSettingsPane
        case .other:
            otherSettingsPane
        case .about:
            aboutSettingsPane
        }
    }

    private var connectionSettingsPane: some View {
        let _ = meter.language
        let channel = meter.displayed.channel
        let statusColor = channel == .offline
            ? Color(red: 0.92, green: 0.34, blue: 0.33)
            : Color(red: 0.22, green: 0.78, blue: 0.45)

        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Text(L10n.t("当前连接状态", "Connection Status"))
                        .font(.system(size: 13))
                    Spacer(minLength: 8)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 7, height: 7)
                        Text(channel.statusTitle)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(channel == .offline ? statusColor : .primary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3.5)
                    .background(statusColor.opacity(0.12), in: Capsule())
                }

                HStack(spacing: 10) {
                    Text(L10n.t("数据源", "Data Source"))
                        .font(.system(size: 13))
                    Spacer(minLength: 8)
                    LiquidGlassMenuDropdown(
                        title: meter.dataSourceButtonTitle,
                        fontSize: 12.5,
                        minWidth: 136,
                        maxWidth: expanded ? 280 : 210
                    ) {
                        if !meter.hasAnyDataSource {
                            Button(L10n.t("请先添加 IoTCloud的MQTT 或 局域网地址", "Add an IoTCloud MQTT account or LAN address first")) {}
                                .disabled(true)
                            Divider()
                            Button(L10n.t("自动", "Auto")) {}
                                .disabled(true)
                            Button(L10n.t("局域网", "LAN")) {}
                                .disabled(true)
                            Button("IoTCloud") {}
                                .disabled(true)
                        } else {
                            let autoTitle = L10n.t("自动（\(meter.autoResolvedSourceLabel)）", "Auto (\(meter.autoResolvedSourceLabel))")
                            Button {
                                meter.selectDataSource(.auto)
                            } label: {
                                if meter.dataSource == .auto {
                                    Label(autoTitle, systemImage: "checkmark")
                                } else {
                                    Text(autoTitle)
                                }
                            }

                            Divider()

                            if meter.lanEntries.isEmpty {
                                Button(L10n.t("局域网", "LAN")) {}
                                    .disabled(true)
                            } else {
                                ForEach(meter.lanEntries) { entry in
                                    let label = L10n.t("局域网 · \(entry.displayAddress)", "LAN · \(entry.displayAddress)")
                                    Button {
                                        meter.selectDataSource(.lan(entry.id))
                                    } label: {
                                        if meter.dataSource == .lan(entry.id) {
                                            Label(label, systemImage: "checkmark")
                                        } else {
                                            Text(label)
                                        }
                                    }
                                }
                            }

                            Divider()

                            if meter.cloudAccounts.isEmpty {
                                Button("IoTCloud") {}
                                    .disabled(true)
                            } else {
                                ForEach(meter.cloudAccounts) { account in
                                    let label = "IoTCloud · \(meter.cloudOptionLabel(for: account))"
                                    Button {
                                        meter.selectDataSource(.cloud(account.id))
                                    } label: {
                                        if meter.dataSource == .cloud(account.id) {
                                            Label(label, systemImage: "checkmark")
                                        } else {
                                            Text(label)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Divider().opacity(0.45)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    Text(L10n.t("局域网传感器", "LAN Sensors"))
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    AdaptiveCompactActionButton(
                        title: meter.isAddingLAN ? L10n.t("取消", "Cancel") : L10n.t("添加地址", "Add Address"),
                        disabled: meter.lanAddingBusy
                    ) {
                        meter.toggleAddingLAN()
                    }
                }

                if !meter.lanEntries.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(meter.lanEntries) { entry in
                            ConnectionEntryPill(
                                title: entry.displayAddress,
                                online: meter.lanOnline[entry.id] ?? true
                            ) {
                                meter.removeLANEndpoint(entry.id)
                            }
                        }
                    }
                }

                if meter.isAddingLAN {
                    HStack(spacing: 8) {
                        TextField(L10n.t("例如 192.168.1.35", "e.g. 192.168.1.35"), text: $meter.lanDraftAddress)
                            .textFieldStyle(.roundedBorder)
                            .disabled(meter.lanAddingBusy)
                            .onSubmit {
                                meter.submitLANAddress()
                            }
                        AdaptivePrimaryButton(
                            title: L10n.t("保存并刷新", "Save & Refresh"),
                            loading: meter.lanAddingBusy,
                            compact: true
                        ) {
                            meter.submitLANAddress()
                        }
                    }
                    if !meter.lanError.isEmpty {
                        Text(meter.lanError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }

            Divider().opacity(0.45)

            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 4) {
                    SubtleExternalLinkButton(title: "IoTCloud", url: meter.cloudDraftNode.webURL)
                        .font(.subheadline.weight(.semibold))
                        .padding(.leading, -6)

                    Menu {
                        ForEach(CloudNode.allCases) { node in
                            Button {
                                meter.cloudDraftNode = node
                            } label: {
                                if meter.cloudDraftNode == node {
                                    Label(node.menuTitle, systemImage: "checkmark")
                                } else {
                                    Text(node.menuTitle)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text("· \(meter.cloudDraftNode.shortTitle)")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 8.5, weight: .semibold))
                                .foregroundStyle(.secondary.opacity(0.8))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Color.primary.opacity(0.05), in: Capsule())
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .disabled(meter.cloudAddingBusy)

                    Spacer(minLength: 6)

                    AdaptiveCompactActionButton(
                        title: meter.isAddingCloud ? L10n.t("取消", "Cancel") : L10n.t("添加MQTT", "Add MQTT"),
                        disabled: meter.cloudAddingBusy
                    ) {
                        meter.toggleAddingCloud()
                    }
                }

                Text(L10n.t("自动发现账号下的大金设备。", "Auto-discover Daikin sensors under your account."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if !meter.cloudAccounts.isEmpty {
                    VStack(spacing: 6) {
                        ForEach(meter.cloudAccounts) { account in
                            ConnectionEntryPill(
                                title: account.username,
                                badge: account.node.badgeTitle,
                                online: meter.cloudOnline[account.id] ?? true
                            ) {
                                meter.removeCloudAccount(account.id)
                            }
                        }
                    }
                }

                if meter.isAddingCloud {
                    CloudUsernameField(
                        defaultUsername: meter.defaultCloudUsername,
                        text: $meter.cloudDraftUsername,
                        usingDefault: $meter.cloudUsingDefaultUsername,
                        disabled: meter.cloudAddingBusy
                    )
                    SecureField(L10n.t("MQTT 密码（仅本次运行有效）", "MQTT Password (session only)"), text: $meter.cloudDraftPassword)
                        .textFieldStyle(.roundedBorder)
                        .disabled(meter.cloudAddingBusy)
                        .onSubmit {
                            meter.submitCloudAccount()
                        }
                    if !meter.cloudError.isEmpty {
                        Text(meter.cloudError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    AdaptivePrimaryButton(
                        title: L10n.t("保存并刷新", "Save & Refresh"),
                        loading: meter.cloudAddingBusy
                    ) {
                        meter.submitCloudAccount()
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private var appearanceSettingsPane: some View {
        let _ = meter.language
        return VStack(alignment: .leading, spacing: 12) {
            if expanded {
                HStack(spacing: 10) {
                    Text(L10n.t("主题", "Theme"))
                        .font(.system(size: 13))
                    Spacer(minLength: 8)
                    ThemeSegmentedPicker(selection: $meter.windowTheme)
                }
                .zIndex(10)
            }

            HStack(spacing: 10) {
                Text(L10n.t("状态栏显示", "Menu Bar Display"))
                    .font(.system(size: 13))
                Spacer(minLength: 8)
                LiquidGlassMenuDropdown(
                    title: meter.menuReading.title,
                    fontSize: 12.5,
                    minWidth: 118
                ) {
                    ForEach(MenuReading.allCases) { choice in
                        Button {
                            meter.menuReading = choice
                        } label: {
                            if meter.menuReading == choice {
                                Label(choice.title, systemImage: "checkmark")
                            } else {
                                Text(choice.title)
                            }
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.t("状态栏窗口背景", "Popover Background"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LiquidGlassSegmentedBar(
                    items: PopoverBackgroundStyle.allCases.map { .init(title: $0.title, value: $0) },
                    selection: $meter.popoverBackground,
                    controlSize: .large,
                    distribution: .fillEqually,
                    roleKind: .tabs
                )
                .frame(maxWidth: .infinity)
                .frame(height: 28)
            }

            SettingsSwitchRow(title: L10n.t("显示菜单栏图标", "Show Menu Bar Icon"), isOn: $meter.showMenuBarIcon)

            SettingsSwitchRow(title: L10n.t("在程序坞显示图标", "Show Dock Icon"), isOn: $meter.showDockIcon)

            AppIconPickerRow(selection: $meter.appIcon)

            Divider().opacity(0.45)

            SettingsSwitchRow(
                title: L10n.t("启用刘海空气面板", "Enable Notch Air Panel"),
                isOn: $meter.notchEnabled,
                disabled: NotchDisplay.screen == nil && !meter.notchEnabled
            )
            if NotchDisplay.screen == nil {
                Text(L10n.t("需要带刘海的内建显示屏", "Requires a built-in MacBook notch display"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if meter.notchEnabled {
                SettingsSwitchRow(title: L10n.t("刘海面板投影", "Notch Panel Shadow"), isOn: $meter.notchShadow)

                HStack(spacing: 10) {
                    Text(L10n.t("刘海外观", "Notch Style"))
                        .font(.system(size: 13))
                    Spacer(minLength: 8)
                    LiquidGlassMenuDropdown(
                        title: meter.notchStyle.title,
                        fontSize: 12.5,
                        minWidth: 136
                    ) {
                        ForEach(NotchStyle.allCases) { style in
                            Button {
                                meter.notchStyle = style
                            } label: {
                                if meter.notchStyle == style {
                                    Label(style.title, systemImage: "checkmark")
                                } else {
                                    Text(style.title)
                                }
                            }
                        }
                    }
                }

                if meter.notchStyle == .liquid {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(L10n.t("液态玻璃调节", "Liquid Glass Tuning"))
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Button(L10n.t("恢复默认", "Reset")) { meter.resetLiquidGlassDefaults() }
                                .buttonStyle(.link)
                                .font(.caption)
                        }
                        if #available(macOS 14, *), !meter.refractionPermission {
                            AdaptiveSecondaryButton(title: L10n.t("授权屏幕录制以启用实时边缘折射…", "Grant Screen Recording for Live Refraction…")) {
                                meter.enableNotchRefraction()
                            }
                            Text(L10n.t("授权后可实时采样并折射面板边缘画面；修改权限后请重启应用。", "Allows real-time edge sampling & refraction; relaunch after granting permission."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        LiquidSliderRow(title: L10n.t("背景压暗", "Darkening"), value: $meter.liquidDarkening,
                                        defaultValue: Meter.defaultLiquidDarkening)
                        LiquidSliderRow(title: L10n.t("高斯模糊", "Gaussian Blur"), value: $meter.liquidBlur,
                                        defaultValue: Meter.defaultLiquidBlur)
                        LiquidSliderRow(title: L10n.t("顶部黑晕", "Top Halo"), value: $meter.liquidHalo,
                                        defaultValue: Meter.defaultLiquidHalo)
                    }
                    .padding(.top, 2)
                }
            }
        }
    }

    private static let appVersion: String = {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.23"
    }()
    private static let githubRepoSlug = "W-H-Chen/daikin-air-notch"
    private static let githubRepoURL = URL(string: "https://github.com/W-H-Chen/daikin-air-notch")!
    private static let githubReleasesURL = URL(string: "https://github.com/W-H-Chen/daikin-air-notch/releases")!

    private var otherSettingsPane: some View {
        let _ = meter.language
        let currentRefreshTitle = meter.customRefreshMode
            ? L10n.t("自定义", "Custom")
            : refreshPresetLabel(meter.refreshInterval)
        let launchAtLoginBinding = Binding(
            get: { meter.launchAtLogin },
            set: { meter.setLaunchAtLogin($0) }
        )
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(L10n.t("语言", "Language"))
                    .font(.system(size: 13))
                Spacer(minLength: 8)
                LiquidGlassMenuDropdown(
                    title: meter.language.title,
                    fontSize: 12.5,
                    minWidth: 104
                ) {
                    ForEach(AppLanguage.allCases) { lang in
                        Button {
                            meter.language = lang
                        } label: {
                            if meter.language == lang {
                                Label(lang.title, systemImage: "checkmark")
                            } else {
                                Text(lang.title)
                            }
                        }
                    }
                }
            }

            SettingsSwitchRow(title: L10n.t("开机自启", "Launch at Login"), isOn: launchAtLoginBinding)

            if meter.launchAtLoginRequiresApproval {
                HStack(spacing: 6) {
                    Text(L10n.t("请在「系统设置 → 登录项」中允许 Skylight", "Allow Skylight in System Settings → Login Items"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button(L10n.t("打开设置", "Open Settings")) {
                        SMAppService.openSystemSettingsLoginItems()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }

            if !meter.launchAtLoginError.isEmpty {
                Text(meter.launchAtLoginError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().opacity(0.45)

            HStack(spacing: 10) {
                Text(L10n.t("读取时间", "Polling Interval"))
                    .font(.system(size: 13))
                LiquidGlassMenuDropdown(
                    title: currentRefreshTitle,
                    fontSize: 12.5,
                    minWidth: 88
                ) {
                    ForEach(refreshPresets, id: \.self) { seconds in
                        let label = refreshPresetLabel(seconds)
                        Button {
                            meter.selectRefreshOption(seconds)
                        } label: {
                            if !meter.customRefreshMode && meter.refreshInterval == seconds {
                                Label(label, systemImage: "checkmark")
                            } else {
                                Text(label)
                            }
                        }
                    }
                    Divider()
                    Button {
                        meter.selectRefreshOption(customRefreshTag)
                    } label: {
                        let customLabel = L10n.t("自定义", "Custom")
                        if meter.customRefreshMode {
                            Label(customLabel, systemImage: "checkmark")
                        } else {
                            Text(customLabel)
                        }
                    }
                }

                if meter.customRefreshMode {
                    TextField(L10n.t("数值", "Value"), text: $meter.customRefreshText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 56)
                        .multilineTextAlignment(.trailing)
                    LiquidGlassMenuDropdown(
                        title: meter.customRefreshUnit.title,
                        fontSize: 12.5,
                        minWidth: 46,
                        horizontalPadding: 8
                    ) {
                        ForEach(RefreshUnit.allCases) { unit in
                            Button {
                                meter.customRefreshUnit = unit
                            } label: {
                                if meter.customRefreshUnit == unit {
                                    Label(unit.title, systemImage: "checkmark")
                                } else {
                                    Text(unit.title)
                                }
                            }
                        }
                    }
                }
            }

            Text(L10n.t(
                "采样数据将自动归档至本地数据库，支持 24h、7天、30天、6个月及全部周期历史曲线查询。",
                "Readings are archived locally in SQLite with 24h, 7D, 30D, 6M, and All-time history charts."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var aboutSettingsPane: some View {
        let _ = meter.language
        let cardShape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        let modalTheme: AppTheme = expanded ? meter.windowTheme : .system
        return VStack(spacing: 0) {
            // Top header: icon + name + version + check updates
            HStack(alignment: .center, spacing: 11) {
                Group {
                    if let nsImage = meter.appIcon.image {
                        Image(nsImage: nsImage)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                    } else {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.accentColor.opacity(0.2))
                    }
                }
                .frame(width: expanded ? 40 : 34, height: expanded ? 40 : 34)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Skylight")
                        .font(.system(size: expanded ? 15 : 14, weight: .semibold))
                    Text(L10n.t("版本 v\(Self.appVersion)", "Version v\(Self.appVersion)"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer(minLength: 8)

                AboutOutlineButton(symbol: "arrow.clockwise", title: L10n.t("检查更新", "Check Updates")) {
                    NSWorkspace.shared.open(Self.githubReleasesURL)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider().opacity(0.45)

            // Repository row
            HStack(spacing: 8) {
                Text(L10n.t("GitHub 仓库", "GitHub Repo"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 6)
                SubtleExternalLinkButton(
                    title: Self.githubRepoSlug,
                    url: Self.githubRepoURL
                )
                .padding(.trailing, -6)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().opacity(0.45)

            // Quick links row (Changelog local modal + Releases + Sponsor QR modal)
            HStack(spacing: 7) {
                AboutOutlineButton(symbol: "doc.text", title: L10n.t("更新日志", "Changelog")) {
                    AboutModalController.shared.showChangelog(theme: modalTheme)
                }
                AboutOutlineButton(symbol: "tag", title: L10n.t("发布版本", "Releases")) {
                    NSWorkspace.shared.open(Self.githubReleasesURL)
                }
                Spacer(minLength: 6)
                AboutOutlineButton(symbol: "hand.thumbsup", title: L10n.t("鼓励一下", "Support")) {
                    AboutModalController.shared.showSponsor(theme: modalTheme)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            // Warm Star banner (sharp top corners, no leading orange star)
            if !meter.hideStarBanner {
                Divider().opacity(0.35)
                Group {
                    if expanded {
                        HStack(spacing: 8) {
                            Text(L10n.t("如果 Skylight 帮到了你，欢迎在 GitHub 点个 Star", "If Skylight helps you, please give it a Star on GitHub"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.primary.opacity(0.85))
                                .lineLimit(1)
                                .minimumScaleFactor(0.88)
                            Spacer(minLength: 6)
                            AboutOutlineButton(symbol: "star", title: L10n.t("去点 Star", "Star")) {
                                NSWorkspace.shared.open(Self.githubRepoURL)
                            }
                            Button {
                                withAnimation(.easeOut(duration: 0.16)) {
                                    meter.hideStarBanner = true
                                }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 18, height: 18)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(L10n.t("关闭提示", "Dismiss"))
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 6) {
                                Text(L10n.t("如果 Skylight 帮到了你，欢迎在 GitHub 点个 Star", "If Skylight helps you, please give it a Star on GitHub"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.primary.opacity(0.85))
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                                Button {
                                    withAnimation(.easeOut(duration: 0.16)) {
                                        meter.hideStarBanner = true
                                    }
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 9.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 16, height: 16)
                                        .contentShape(Circle())
                                }
                                .buttonStyle(.plain)
                                .help(L10n.t("关闭提示", "Dismiss"))
                            }
                            AboutOutlineButton(symbol: "star", title: L10n.t("去点 Star", "Star")) {
                                NSWorkspace.shared.open(Self.githubRepoURL)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    ExactRectangleShape()
                        .fill(Color.orange.opacity(0.10))
                )
            }
        }
        .background(Color.primary.opacity(0.025), in: cardShape)
        .clipShape(cardShape)
        .overlay(
            cardShape.strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
        )
    }
}

@MainActor
private final class WindowChromeMetrics: ObservableObject {
    @Published var sideMargin: CGFloat = 19
    @Published var topMargin: CGFloat = 19
    weak var modeControlView: NSView?
    var accessoryWidthConstraint: NSLayoutConstraint?
}

private struct TrafficLightMetricsReader: NSViewRepresentable {
    let metrics: WindowChromeMetrics

    func makeNSView(context: Context) -> MetricsProbeView {
        let view = MetricsProbeView()
        view.metrics = metrics
        return view
    }

    func updateNSView(_ nsView: MetricsProbeView, context: Context) {
        nsView.metrics = metrics
        nsView.measure()
    }

    final class MetricsProbeView: NSView {
        weak var metrics: WindowChromeMetrics?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.measure() }
        }

        override func layout() {
            super.layout()
            measure()
        }

        func measure() {
            guard let window,
                  let metrics,
                  let closeBtn = window.standardWindowButton(.closeButton),
                  let superview = closeBtn.superview else { return }

            let closeRect = superview.convert(closeBtn.frame, to: nil)
            let winSize = window.frame.size
            let leading = round(closeRect.minX)
            let top = round(winSize.height - closeRect.maxY)

            let validSide = (leading >= 8 && leading <= 48) ? leading : metrics.sideMargin
            let validTop = (top >= 8 && top <= 40) ? top : validSide

            // Sync top-right NSToolbarPlatterView outer glass border to match traffic light's left margin
            if let modeView = metrics.modeControlView,
               modeView.window === window,
               let accWidth = metrics.accessoryWidthConstraint {
                var platterView: NSView = modeView
                var cursor: NSView? = modeView
                while let current = cursor {
                    if String(describing: type(of: current)).contains("Platter") {
                        platterView = current
                        break
                    }
                    cursor = current.superview
                }
                let platterRect = platterView.convert(platterView.bounds, to: nil)
                let currentTrailing = winSize.width - platterRect.maxX
                let currentSpacer = accWidth.constant
                let baseToolbarMargin = currentTrailing - currentSpacer
                let desiredSpacer = max(0, round(validSide - baseToolbarMargin))
                if abs(currentSpacer - desiredSpacer) > 0.5 {
                    accWidth.constant = desiredSpacer
                }
            }

            if abs(metrics.sideMargin - validSide) > 0.5 || abs(metrics.topMargin - validTop) > 0.5 {
                DispatchQueue.main.async { [weak metrics] in
                    guard let metrics else { return }
                    if abs(metrics.sideMargin - validSide) > 0.5 {
                        metrics.sideMargin = validSide
                    }
                    if abs(metrics.topMargin - validTop) > 0.5 {
                        metrics.topMargin = validTop
                    }
                }
            }
        }
    }
}

private struct PanelHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

@MainActor
final class MainWindow: NSObject, ObservableObject, NSToolbarDelegate, NSWindowDelegate {
    private static let titleItemID = NSToolbarItem.Identifier("SkylightTitleItem")
    private static let modeItemID = NSToolbarItem.Identifier("SkylightModeItem")
    private static let savedDashboardSizeKey = "SkylightDashboardContentSize"
    private static let settingsTargetWidth: CGFloat = 584

    private var controller: NSWindowController?
    private weak var meter: Meter?
    private let chrome = WindowChromeMetrics()
    private var segmentedControl: NSSegmentedControl?
    private var modeCancellable: AnyCancellable?
    private var themeCancellable: AnyCancellable?
    private var languageCancellable: AnyCancellable?
    private var savedDashboardSize = NSSize(width: 900, height: 660)
    private var measuredPanelHeight: CGFloat = 0
    private var isProgrammaticResize = false
    private var wasEditing = false

    func open(meter: Meter) {
        self.meter = meter
        if controller == nil {
            if let str = UserDefaults.standard.string(forKey: Self.savedDashboardSizeKey) {
                let parsed = NSSizeFromString(str)
                if parsed.width >= 640 && parsed.height >= 460 {
                    savedDashboardSize = parsed
                }
            }
            wasEditing = meter.editing

            let root = DashboardWindow(meter: meter, chrome: chrome) { [weak self] panelHeight in
                self?.handlePanelHeightChanged(panelHeight)
            }
            let host = NSHostingView(rootView: root)

            let initialSize = meter.editing
                ? NSSize(width: Self.settingsTargetWidth, height: 380)
                : savedDashboardSize

            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: initialSize),
                styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            window.delegate = self
            window.title = "Skylight"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.toolbarStyle = .unified

            let toolbar = NSToolbar(identifier: "SkylightMainToolbar")
            toolbar.delegate = self
            toolbar.displayMode = .iconOnly
            toolbar.allowsUserCustomization = false
            window.toolbar = toolbar

            let trailingAccessory = NSTitlebarAccessoryViewController()
            trailingAccessory.layoutAttribute = .right
            let spacerView = NSView(frame: NSRect(x: 0, y: 0, width: 11, height: 1))
            spacerView.translatesAutoresizingMaskIntoConstraints = false
            let widthConstraint = spacerView.widthAnchor.constraint(equalToConstant: 11)
            NSLayoutConstraint.activate([
                widthConstraint,
                spacerView.heightAnchor.constraint(equalToConstant: 1)
            ])
            chrome.accessoryWidthConstraint = widthConstraint
            trailingAccessory.view = spacerView
            window.addTitlebarAccessoryViewController(trailingAccessory)

            window.contentView = host
            window.appearance = meter.windowTheme.nsAppearance
            updateSizeConstraints(for: window, isEditing: meter.editing)
            window.isReleasedWhenClosed = false
            window.center()
            controller = NSWindowController(window: window)

            modeCancellable = Publishers.CombineLatest(
                meter.$editing.removeDuplicates(),
                meter.$settingsCategory.removeDuplicates()
            )
            .receive(on: RunLoop.main)
            .sink { [weak self] isEditing, _ in
                self?.syncToolbarAndWindow(isEditing: isEditing)
            }

            themeCancellable = meter.$windowTheme
                .removeDuplicates()
                .receive(on: RunLoop.main)
                .sink { [weak self] theme in
                    self?.controller?.window?.appearance = theme.nsAppearance
                }

            languageCancellable = meter.$language
                .removeDuplicates()
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    self?.segmentedControl?.setLabel(L10n.t("空气数据", "Air Data"), forSegment: 0)
                    self?.segmentedControl?.setLabel(L10n.t("设置", "Settings"), forSegment: 1)
                }
        } else {
            controller?.window?.appearance = meter.windowTheme.nsAppearance
            segmentedControl?.setLabel(L10n.t("空气数据", "Air Data"), forSegment: 0)
            segmentedControl?.setLabel(L10n.t("设置", "Settings"), forSegment: 1)
            segmentedControl?.selectedSegment = meter.editing ? 1 : 0
        }
        NSApp.activate(ignoringOtherApps: true)
        controller?.showWindow(nil)
        controller?.window?.makeKeyAndOrderFront(nil)
        if meter.editing {
            DispatchQueue.main.async { [weak self] in
                self?.resizeToSettingsContent(animated: false)
            }
        }
    }

    @objc private func modeSegmentChanged(_ sender: NSSegmentedControl) {
        // Avoid wrapping window-resize mode transition in SwiftUI spring animation
        meter?.setEditing(sender.selectedSegment == 1, animated: false)
    }

    func windowDidResize(_ notification: Notification) {
        guard !isProgrammaticResize,
              let window = controller?.window,
              let meter, !meter.editing else { return }
        let contentSize = window.contentRect(forFrameRect: window.frame).size
        if contentSize.width >= 640 && contentSize.height >= 460 {
            savedDashboardSize = contentSize
            UserDefaults.standard.set(NSStringFromSize(contentSize), forKey: Self.savedDashboardSizeKey)
        }
    }

    private func handlePanelHeightChanged(_ height: CGFloat) {
        guard height > 80 else { return }
        let changed = abs(height - measuredPanelHeight) > 1.0
        measuredPanelHeight = height
        if changed, meter?.editing == true {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.meter?.editing == true else { return }
                self.resizeToSettingsContent(animated: self.controller?.window?.isVisible == true)
            }
        }
    }

    private func updateSizeConstraints(for window: NSWindow, isEditing: Bool) {
        window.standardWindowButton(.zoomButton)?.isEnabled = !isEditing
        if isEditing {
            window.contentMinSize = NSSize(width: Self.settingsTargetWidth, height: 200)
            window.contentMaxSize = NSSize(width: Self.settingsTargetWidth, height: 1200)
        } else {
            window.contentMinSize = NSSize(width: 640, height: 460)
            window.contentMaxSize = NSSize(width: 10000, height: 10000)
        }
    }

    private func syncToolbarAndWindow(isEditing: Bool) {
        let targetSegment = isEditing ? 1 : 0
        if segmentedControl?.selectedSegment != targetSegment {
            segmentedControl?.selectedSegment = targetSegment
        }
        guard let window = controller?.window else { return }
        if isEditing {
            if !wasEditing {
                let currentContent = window.contentRect(forFrameRect: window.frame).size
                if currentContent.width >= 640 && currentContent.height >= 460 {
                    savedDashboardSize = currentContent
                    UserDefaults.standard.set(NSStringFromSize(currentContent), forKey: Self.savedDashboardSizeKey)
                }
            }
            wasEditing = true
            if meter?.detail != nil {
                meter?.detail = nil
            }
            // Relax constraints during frame transition so AppKit never clamps or conflicts
            window.contentMinSize = NSSize(width: 480, height: 180)
            window.contentMaxSize = NSSize(width: 10000, height: 10000)
            window.standardWindowButton(.zoomButton)?.isEnabled = false
            DispatchQueue.main.async { [weak self] in
                self?.resizeToSettingsContent(animated: true)
            }
        } else {
            wasEditing = false
            updateSizeConstraints(for: window, isEditing: false)
            applyContentSize(savedDashboardSize, to: window, lockAfter: false, animated: true)
        }
    }

    private func resizeToSettingsContent(animated: Bool) {
        guard let window = controller?.window, meter?.editing == true else { return }
        window.contentView?.layoutSubtreeIfNeeded()
        let topInset = max(44, window.frame.height - window.contentLayoutRect.height)
        let panelH = measuredPanelHeight > 80 ? measuredPanelHeight : 300
        let target = NSSize(width: Self.settingsTargetWidth, height: ceil(panelH + topInset))
        applyContentSize(target, to: window, lockAfter: true, animated: animated)
    }

    private func applyContentSize(_ targetContentSize: NSSize, to window: NSWindow,
                                  lockAfter: Bool, animated: Bool) {
        let currentFrame = window.frame
        var newFrame = window.frameRect(forContentRect: NSRect(origin: .zero, size: targetContentSize))
        // Keep top-right or top-center smoothly anchored inside visible screen bounds
        newFrame.origin.x = round(currentFrame.midX - newFrame.width * 0.5)
        newFrame.origin.y = round(currentFrame.maxY - newFrame.height)

        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            if newFrame.width > visible.width { newFrame.size.width = visible.width }
            if newFrame.height > visible.height { newFrame.size.height = visible.height }
            newFrame.origin.x = max(visible.minX + 8, min(visible.maxX - newFrame.width - 8, newFrame.origin.x))
            newFrame.origin.y = max(visible.minY + 8, min(visible.maxY - newFrame.height, newFrame.origin.y))
        }

        guard abs(newFrame.width - currentFrame.width) > 1 || abs(newFrame.height - currentFrame.height) > 1 else {
            if lockAfter {
                window.contentMinSize = targetContentSize
                window.contentMaxSize = targetContentSize
            }
            return
        }

        if lockAfter {
            // Relax constraints before setFrame so dynamic settings height changes are never clamped
            window.contentMinSize = NSSize(width: 480, height: 180)
            window.contentMaxSize = NSSize(width: 10000, height: 10000)
        }
        isProgrammaticResize = true
        let shouldAnimate = animated && window.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.setFrame(newFrame, display: true, animate: shouldAnimate)
        isProgrammaticResize = false
        if lockAfter, meter?.editing == true {
            let finalContent = window.contentRect(forFrameRect: window.frame).size
            window.contentMinSize = finalContent
            window.contentMaxSize = finalContent
        }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.titleItemID, .flexibleSpace, Self.modeItemID]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.titleItemID, .flexibleSpace, Self.modeItemID]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        if itemIdentifier == Self.titleItemID {
            let item = NSToolbarItem(itemIdentifier: itemIdentifier)
            let label = NSTextField(labelWithString: "Skylight")
            label.font = .systemFont(ofSize: 14, weight: .semibold)
            label.textColor = .secondaryLabelColor
            item.view = label
            item.visibilityPriority = .high
            return item
        }
        guard itemIdentifier == Self.modeItemID else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        let seg = NSSegmentedControl(labels: [L10n.t("空气数据", "Air Data"), L10n.t("设置", "Settings")], trackingMode: .selectOne,
                                     target: self, action: #selector(modeSegmentChanged(_:)))
        seg.controlSize = .large
        seg.segmentDistribution = .fillEqually
        seg.setWidth(76, forSegment: 0)
        seg.setWidth(76, forSegment: 1)
        if #available(macOS 26.0, *) {
            seg.borderShape = .capsule
        }
        if #available(macOS 27.0, *) {
            seg.role = .tabs
        }
        seg.selectedSegment = (meter?.editing == true) ? 1 : 0
        self.segmentedControl = seg
        self.chrome.modeControlView = seg
        item.view = seg
        item.visibilityPriority = .high
        return item
    }
}

@main struct SkylightApp: App {
    @StateObject private var meter: Meter
    @StateObject private var mainWindow = MainWindow()
    @StateObject private var notch: NotchDisplay

    init() {
        CloudSessionStore.loadSessionInput()
        let meter = Meter()
        let notch = NotchDisplay()
        _meter = StateObject(wrappedValue: meter)
        _notch = StateObject(wrappedValue: notch)
        Task { @MainActor in
            meter.applyDockIconPolicy(keepWindowFocus: false)
            meter.appIcon.applyToApplication(persistBundleIcon: false)
            notch.connect(meter)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            Panel(meter: meter, openMainWindow: { mainWindow.open(meter: meter) })
        } label: {
            MenuReadingImage(
                choice: meter.menuReading,
                display: meter.displayed,
                showIcon: meter.showMenuBarIcon
            )
        }.menuBarExtraStyle(.window)
    }
}

struct MetricDetailTarget: Identifiable, Hashable {
    let device: String
    let historyKey: String
    let metric: Int
    var id: Self { self }
}

private struct DashboardWindow: View {
    @ObservedObject var meter: Meter
    @ObservedObject var chrome: WindowChromeMetrics
    var onPanelHeightChange: ((CGFloat) -> Void)? = nil

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                Panel(
                    meter: meter,
                    expanded: true,
                    chromeMargin: chrome.sideMargin,
                    bottomMargin: chrome.sideMargin
                )
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .preference(key: PanelHeightKey.self, value: geo.size.height)
                    }
                )
            }
            .scrollDisabled(meter.editing)
            .onPreferenceChange(PanelHeightKey.self) { height in
                onPanelHeightChange?(height)
            }

            TrafficLightMetricsReader(metrics: chrome)
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)

            if let target = meter.detail {
                Color.black.opacity(0.22)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.16)) {
                            meter.detail = nil
                        }
                    }
                    .transition(.opacity)

                MetricDetail(meter: meter, target: target) {
                    withAnimation(.easeOut(duration: 0.16)) {
                        meter.detail = nil
                    }
                }
                .transition(.scale(scale: 0.96).combined(with: .opacity))
                .zIndex(10)
            }
        }
    }
}

@MainActor
private final class DetailOptions: ObservableObject {
    @Published var range = HistoryRange.day
    @Published var points: [HistoryPoint] = []
}

private struct MetricDetail: View {
    @ObservedObject var meter: Meter
    let target: MetricDetailTarget
    let onClose: () -> Void
    @StateObject private var options = DetailOptions()

    private var index: Int { target.metric }
    private var title: String { index == 0 ? L10n.t("二氧化碳 CO₂", "Carbon Dioxide CO₂") : titles[index] }
    private var display: DeviceDisplay { meter.devices[target.device] ?? DeviceDisplay(name: "") }

    private var accentColor: Color {
        if let val = display.readings[index].number, !display.stale,
           let tone = metricToneColor(index: index, value: val) {
            return tone
        }
        return Color(red: 0.22, green: 0.78, blue: 0.56)
    }

    private func format(_ value: Double) -> String {
        let text = String(format: index == 3 || index == 4 ? "%.1f" : "%.0f", value)
        return text + " " + units[index]
    }

    var body: some View {
        let points = options.points
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.title2.weight(.semibold))
                    if !display.name.isEmpty {
                        Text(display.name).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                TrafficLightCloseCircleButton(action: onClose)
            }

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(display.readings[index].text)
                    .font(.system(size: 32, weight: .semibold, design: .rounded))
                    .foregroundStyle(display.stale ? .secondary : .primary)
                    .monospacedDigit()
                Text(display.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HistoryRangeSwitcher(selection: $options.range)
                .onChange(of: options.range) { _ in
                    loadPoints()
                }

            if points.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "chart.xyaxis.line").font(.title2)
                    Text(L10n.t("暂无记录", "No history"))
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 240)
            } else {
                AreaGradientTrendChart(
                    points: points,
                    metricIndex: index,
                    range: options.range,
                    accent: accentColor,
                    compact: false,
                    interactive: true
                )
                .frame(height: 240)

                statistics(points)
            }
        }
        .padding(24)
        .frame(width: 640)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .shadow(color: .black.opacity(0.22), radius: 28, y: 12)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 1)
        )
        .onAppear {
            options.range = meter.overviewRange
            loadPoints()
        }
        .onChange(of: meter.historyRevision) { _ in loadPoints() }
    }

    private func loadPoints() {
        options.points = meter.points(for: target, range: options.range)
    }

    private func statistics(_ points: [HistoryPoint]) -> some View {
        let count = max(1, points.reduce(0) { $0 + $1.count })
        let average = points.reduce(0.0) { $0 + $1.average * Double($1.count) } / Double(count)
        return HStack {
            statistic(L10n.t("最低", "Min"), points.map(\.minimum).min().map(format) ?? "—")
            statistic(L10n.t("平均", "Avg"), format(average))
            statistic(L10n.t("最高", "Max"), points.map(\.maximum).max().map(format) ?? "—")
            statistic(L10n.t("采样数", "Samples"), String(points.reduce(0) { $0 + $1.count }))
        }
    }

    private func statistic(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
