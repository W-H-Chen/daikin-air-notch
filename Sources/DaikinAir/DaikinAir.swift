import SwiftUI
import AppKit
import Charts
import Foundation
import CoreFoundation

let titles = ["CO₂", "PM2.5", "PM10", "温度", "湿度", "TVOC"]
let ids = ["co2", "pm25", "pm10", "temperature", "humidity", "tvoc"]
let units = ["ppm", "µg/m³", "µg/m³", "°C", "%", "ppb"]
let refreshIntervals = [15, 20, 30, 60, 120, 300]

func refreshIntervalLabel(_ seconds: Int) -> String {
    seconds < 60 ? "\(seconds) 秒" : "\(seconds / 60) 分钟"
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
    var name: String
    var readings = ids.map { _ in Reading() }
    var history = ids.map { _ in MetricHistory() }
    var detail = "等待设备读数"
    var stale = true

    mutating func update(_ values: [Reading]?, source: String, fresh: Bool, unavailable: String,
                         interval: Int, now: Date = Date()) {
        for index in history.indices {
            history[index].record(fresh ? values?[index].number : nil, at: now, interval: interval)
        }
        guard let values else {
            stale = true
            detail = unavailable + (readings.contains { $0.number != nil } ? " · 未更新" : "")
            return
        }
        readings = values
        stale = !fresh
        guard fresh else {
            detail = unavailable + " · 缓存读数"
            return
        }
        guard values.contains(where: { $0.number != nil }) else {
            detail = source + " · 暂无有效读数"
            return
        }
        detail = source + " · " + now.formatted(date: .omitted, time: .standard)
    }
}

@MainActor final class Meter: ObservableObject {
    private static let localID = "local"
    @Published var address = UserDefaults.standard.string(forKey: "sensorURL") ?? ""
    @Published private(set) var devices: [String: DeviceDisplay] = [:]
    @Published private(set) var preferred = UserDefaults.standard.string(forKey: "selectedSensor")
    @Published var editing = false
    @Published var draft = ""
    @Published var error = ""
    @Published var busy = false
    @Published var cloud = CloudSettings.saved
    @Published var cloudPassword = ""
    @Published private(set) var cloudStatus = ""
    @Published private(set) var refreshInterval = 20
    @Published private(set) var historyRevision = 0
    @Published var detail: MetricDetailTarget?
    @Published var menuReading = MenuReading(rawValue: UserDefaults.standard.string(forKey: "menuReading") ?? "") ?? .co2 {
        didSet { UserDefaults.standard.set(menuReading.rawValue, forKey: "menuReading") }
    }
    @Published var notchEnabled = UserDefaults.standard.bool(forKey: "notchEnabled") {
        didSet { UserDefaults.standard.set(notchEnabled, forKey: "notchEnabled") }
    }
    @Published var notchStyle = NotchStyle(rawValue: UserDefaults.standard.string(forKey: "notchStyle") ?? "") ?? .gradient {
        didSet { UserDefaults.standard.set(notchStyle.rawValue, forKey: "notchStyle") }
    }
    @Published var notchShadow = UserDefaults.standard.object(forKey: "notchShadow") as? Bool ?? true {
        didSet { UserDefaults.standard.set(notchShadow, forKey: "notchShadow") }
    }
    @Published var notchRefractionEnabled = UserDefaults.standard.bool(forKey: "notchRefractionEnabled") {
        didSet { UserDefaults.standard.set(notchRefractionEnabled, forKey: "notchRefractionEnabled") }
    }
    @Published private(set) var refractionPermission = CGPreflightScreenCaptureAccess()

    func enableNotchRefraction() {
        if #available(macOS 14, *) {
            notchRefractionEnabled = true
            refractionPermission = CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess()
        }
    }

    func checkNotchRefractionPermission() {
        refractionPermission = CGPreflightScreenCaptureAccess()
    }

    private let historyStore = HistoryStore()
    private var configurationVersion = 0
    private var ticker: Timer?
    private var localDevice = deviceID(UserDefaults.standard.string(forKey: "localSensorID")
                                       ?? UserDefaults.standard.string(forKey: "cloudDeviceID"))

    var deviceIDs: [String] {
        devices.keys.sorted {
            if $0 == Self.localID { return $1 != Self.localID }
            return $1 != Self.localID && $0 < $1
        }
    }

    var selection: String {
        if let preferred, devices[preferred] != nil { return preferred }
        if let localDevice, devices[localDevice]?.stale == false { return localDevice }
        if devices[Self.localID]?.stale == false { return Self.localID }
        return deviceIDs.first { devices[$0]?.stale == false }
            ?? deviceIDs.first { $0 != Self.localID }
            ?? deviceIDs.first ?? ""
    }

    var displayed: DeviceDisplay {
        devices[selection] ?? DeviceDisplay(name: "", detail: cloudStatus.isEmpty ? "等待设备读数" : cloudStatus)
    }

    init() {
        let saved = UserDefaults.standard.integer(forKey: "refreshInterval")
        if refreshIntervals.contains(saved) { refreshInterval = saved }
        scheduleRefresh()
        Task { await refresh() }
    }

    private func scheduleRefresh() {
        ticker?.invalidate()
        let timer = Timer(timeInterval: Double(refreshInterval), repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    func setRefreshInterval(_ seconds: Int) {
        guard refreshIntervals.contains(seconds), seconds != refreshInterval else { return }
        refreshInterval = seconds
        UserDefaults.standard.set(seconds, forKey: "refreshInterval")
        scheduleRefresh()
    }

    func select(_ id: String) {
        guard id.isEmpty || devices[id] != nil else { return }
        preferred = id.isEmpty ? nil : id
        UserDefaults.standard.set(preferred, forKey: "selectedSensor")
    }

    func saveSettings() {
        let input = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let url = server(input)
        guard input.isEmpty || url != nil else { error = "请检查设备地址"; return }
        let username = cloud.username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard username.utf8.count <= 256, cloudPassword.utf8.count <= 1024 else {
            error = "MQTT 用户名或密码过长"
            return
        }
        let previous = CloudSettings.saved
        let settings = CloudSettings(username: username)
        guard settings.save(password: cloudPassword) else {
            error = "请输入 MQTT 密码"
            return
        }
        configurationVersion += 1
        let newAddress = url?.absoluteString ?? ""
        let defaults = UserDefaults.standard
        if address != newAddress {
            localDevice = nil
            defaults.removeObject(forKey: "localSensorID")
            devices.removeValue(forKey: Self.localID)
        }
        defaults.removeObject(forKey: "cloudDeviceID")
        if let localDevice { defaults.set(localDevice, forKey: "localSensorID") }
        if previous != settings {
            devices = devices.filter { $0.key == Self.localID }
            preferred = nil
            defaults.removeObject(forKey: "selectedSensor")
        }
        address = newAddress
        defaults.set(address, forKey: "sensorURL")
        cloudPassword = ""
        editing = false
        error = ""
        cloudStatus = ""
        Task { await refresh() }
    }

    private func loadCloud(_ settings: CloudSettings) async throws -> [String: CloudDevice] {
        guard !settings.username.isEmpty else { return [:] }
        guard let password = settings.password() else { throw CloudFailure.credentials }
        return try await cloudDevices(settings, password: password)
    }

    private func historyKey(_ id: String) -> String {
        id == Self.localID ? "lan:" + address : id
    }

    func points(for target: MetricDetailTarget, range: HistoryRange) -> [HistoryPoint] {
        let now = Date()
        let stored = historyStore?.points(device: target.historyKey, metric: target.metric, range: range, now: now) ?? []
        guard range == .hours, historyKey(target.device) == target.historyKey,
              let recent = devices[target.device]?.history[target.metric].samples, let first = recent.first else {
            return stored
        }
        let live = recent.filter { now.timeIntervalSince($0.id) <= range.duration }.map {
            HistoryPoint(id: $0.id, average: $0.value, minimum: $0.value, maximum: $0.value, count: 1)
        }
        let bucketStart = Date(timeIntervalSince1970: floor(first.id.timeIntervalSince1970 / 300) * 300)
        return stored.filter { $0.id < bucketStart } + live
    }

    func showDetail(_ metric: Int) {
        let id = selection
        guard !id.isEmpty else { return }
        detail = MetricDetailTarget(device: id, historyKey: historyKey(id), metric: metric)
    }

    func refresh() async {
        guard !busy else { return }
        let version = configurationVersion
        let settings = CloudSettings.saved
        let url = server(address)
        busy = true
        async let remote = loadCloud(settings)
        let local = if let url { await fetch(url) } else { nil as LocalSnapshot? }
        var cloudList: [String: CloudDevice] = [:]
        var cloudError: String?
        do {
            cloudList = try await remote
        } catch let error as CloudFailure {
            cloudError = error.label
        } catch {
            cloudError = "IoTCloud · 连接失败"
        }
        busy = false
        guard version == configurationVersion else { await refresh(); return }

        if let identity = local?.deviceID {
            localDevice = identity
            UserDefaults.standard.set(identity, forKey: "localSensorID")
        }
        let localKey = localDevice ?? Self.localID
        let hasLocalReadings = local?.readings.contains { $0.number != nil } == true
        var recorded: [String: [Reading]] = [:]
        let sampleTime = Date()
        var updated = cloudError == nil ? [:] : devices
        let nameCounts = Dictionary(grouping: cloudList.values, by: \.name).mapValues(\.count)
        for (id, cloud) in cloudList {
            let suffix = " · " + id.suffix(6).uppercased()
            let name = cloud.name.isEmpty ? "DAIKIN" + suffix
                : cloud.name + (nameCounts[cloud.name, default: 0] > 1 ? suffix : "")
            var display = devices[id] ?? DeviceDisplay(name: name)
            display.name = name
            if id != localKey || !hasLocalReadings {
                if cloud.fresh, let readings = cloud.readings { recorded[historyKey(id)] = readings }
                display.update(cloud.readings, source: "IoTCloud", fresh: cloud.fresh,
                               unavailable: cloud.subscriptionDenied ? "IoTCloud · 无权订阅读数"
                                   : cloud.online == false ? "IoTCloud · 设备离线" : "IoTCloud · 暂无新读数", interval: refreshInterval, now: sampleTime)
            }
            updated[id] = display
        }
        if let cloudError {
            for id in updated.keys where id != localKey {
                updated[id]?.update(nil, source: "IoTCloud", fresh: false, unavailable: cloudError, interval: refreshInterval, now: sampleTime)
            }
        }
        if url != nil, hasLocalReadings || updated[localKey] == nil || cloudError != nil {
            let name = localKey == Self.localID ? "局域网传感器" : "DAIKIN · " + localKey.suffix(6).uppercased()
            var display = updated[localKey] ?? devices[localKey] ?? DeviceDisplay(name: name)
            display.update(local?.readings, source: "局域网", fresh: local != nil,
                           unavailable: "局域网 · 无法连接", interval: refreshInterval, now: sampleTime)
            if localKey != Self.localID || local != nil || settings.username.isEmpty || devices[localKey] != nil {
                updated[localKey] = display
            }
        }
        if let local, hasLocalReadings { recorded[historyKey(localKey)] = local.readings }
        if !recorded.isEmpty {
            historyStore?.record(recorded, at: sampleTime)
            historyRevision += 1
        }
        devices = updated
        if local?.deviceID != nil && preferred == Self.localID { select(localKey) }
        cloudStatus = cloudError ?? (!settings.username.isEmpty && cloudList.isEmpty ? "IoTCloud · 未发现大金设备" : "")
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
    let label: String
    let tone: MetricTone

    init(_ limit: Double, _ label: String, _ tone: MetricTone) {
        id = limit
        self.label = label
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
    .init(maximum: 2500, bands: [.init(1000, "舒适", .good), .init(1500, "偏高", .caution), .init(.infinity, "建议通风", .high)]),
    .init(maximum: 250, bands: [.init(35, "优", .good), .init(60, "良", .good), .init(115, "轻度", .caution),
                              .init(150, "中度", .caution), .init(250, "重度", .high), .init(.infinity, "严重", .high)]),
    .init(maximum: 420, bands: [.init(50, "优", .good), .init(120, "良", .good), .init(250, "轻度", .caution),
                              .init(350, "中度", .caution), .init(420, "重度", .high), .init(.infinity, "严重", .high)]),
    .init(maximum: 40, bands: [.init(18, "偏凉", .caution), .init(26, "舒适", .good), .init(.infinity, "偏热", .caution)]),
    .init(maximum: 100, bands: [.init(40, "偏干", .caution), .init(60, "舒适", .good), .init(.infinity, "偏湿", .caution)]),
    .init(maximum: 1000, bands: [.init(300, "参考内", .good), .init(.infinity, "建议通风", .caution)])
]

private struct MetricCard: View {
    let index: Int
    let display: DeviceDisplay
    let expanded: Bool

    private var reading: Reading { display.readings[index] }
    private var history: [Sample] { display.history[index].samples }
    private var scale: MetricScale { metricScales[index] }
    private var grade: MetricBand? {
        guard !display.stale, let value = reading.number else { return nil }
        return scale.band(for: value)
    }
    private var tint: Color { grade?.tone.color ?? .secondary }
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
                Text(expanded && index == 0 ? "二氧化碳 CO₂" : titles[index])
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
                    .font(.system(size: expanded ? 37 : 23, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(display.stale ? Color.secondary : Color.primary)
                if parts.count == 2 {
                    Text(String(parts[1]))
                        .font(expanded ? .callout : .caption)
                        .foregroundStyle(.secondary)
                }
                if let change = recentChange {
                    Spacer(minLength: 3)
                    Text((change > 0 ? "+" : "") + formatted(change) + " / 10 分钟")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)

            referenceScale
            if expanded {
                Divider()
                trend
            }
        }
        .padding(expanded ? 17 : 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: expanded ? 15 : 10)
                .fill(expanded ? Color(nsColor: .controlBackgroundColor) : Color.primary.opacity(0.04))
        }
        .overlay {
            RoundedRectangle(cornerRadius: expanded ? 15 : 10)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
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
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("最近 2 小时").font(.caption)
                Spacer(minLength: 0)
                if let min = history.map(\.value).min(), let max = history.map(\.value).max() {
                    Text("\(formatted(min))–\(formatted(max)) \(units[index])")
                        .font(.caption2.monospacedDigit())
                        .lineLimit(1)
                }
            }
            .foregroundStyle(.secondary)
            if history.isEmpty {
                Text("等待读数")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                Chart(history) { point in
                    LineMark(x: .value("时间", point.id), y: .value(units[index], point.value),
                             series: .value("时段", point.segment))
                        .foregroundStyle(tint)
                        .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    PointMark(x: .value("时间", point.id), y: .value(units[index], point.value))
                        .foregroundStyle(tint)
                        .symbolSize(8)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) {
                        AxisGridLine(stroke: StrokeStyle(dash: [2, 3]))
                        AxisValueLabel(format: .dateTime.hour().minute())
                    }
                }
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) {
                        AxisGridLine(stroke: StrokeStyle(dash: [2, 3]))
                        AxisValueLabel()
                    }
                }
                .frame(height: 80)
                .accessibilityLabel("\(titles[index])最近两小时走势")
            }
        }
    }
}

struct Panel: View {
    @ObservedObject var meter: Meter
    var openMainWindow: (() -> Void)? = nil
    var expanded = false


    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("室内空气").font(.headline)
                Spacer()
                if let openMainWindow {
                    Button(action: openMainWindow) {
                        Label("打开主窗口", systemImage: "macwindow")
                            .labelStyle(.iconOnly)
                    }
                    .help("打开主窗口")
                }
                Button {
                    meter.draft = meter.address
                    meter.cloud = .saved
                    meter.cloudPassword = ""
                    meter.error = ""
                    meter.checkNotchRefractionPermission()
                    meter.editing.toggle()
                } label: {
                    Image(systemName: "gearshape")
                }.help("连接设置")
            }
            if meter.editing {
                Picker("读取间隔", selection: Binding(
                    get: { meter.refreshInterval },
                    set: { meter.setRefreshInterval($0) }
                )) {
                    ForEach(refreshIntervals, id: \.self) { seconds in
                        Text(refreshIntervalLabel(seconds)).tag(seconds)
                    }
                }
                Picker("状态栏显示", selection: $meter.menuReading) {
                    ForEach(MenuReading.allCases) { choice in
                        Text(choice.title).tag(choice)
                    }
                }
                Toggle("启用刘海空气面板", isOn: $meter.notchEnabled)
                    .disabled(NotchDisplay.screen == nil && !meter.notchEnabled)
                if NotchDisplay.screen == nil {
                    Text("需要带刘海的内建显示屏").font(.caption).foregroundStyle(.secondary)
                }
                Picker("刘海外观", selection: $meter.notchStyle) {
                    ForEach(NotchStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                Toggle("刘海面板投影", isOn: $meter.notchShadow)
                if meter.notchStyle == .liquid {
                    if #available(macOS 14, *) {
                        if meter.refractionPermission {
                            Toggle("整块玻璃折射", isOn: $meter.notchRefractionEnabled)
                        } else {
                            Button("启用整块玻璃折射…") { meter.enableNotchRefraction() }
                            Text("仅在刘海展开时读取面板附近的画面。需要 macOS 屏幕录制权限，画面只在本机内存中处理。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Divider()
                Text("局域网地址可选。").font(.callout)
                TextField("例如 192.168.1.35", text: $meter.draft)
                Divider()
                Text("IoTCloud · 中国节点").font(.headline)
                Text("自动发现账号下的大金设备。用户名留空可关闭。").font(.caption)
                TextField("MQTT 用户名", text: $meter.cloud.username)
                SecureField("MQTT 密码（仅本次运行有效）", text: $meter.cloudPassword)
                if !meter.error.isEmpty { Text(meter.error).font(.caption).foregroundColor(.red) }
                Button("保存并刷新") { meter.saveSettings() }
            } else {
                if !meter.deviceIDs.isEmpty {
                    Picker("传感器", selection: Binding(
                        get: { meter.preferred.flatMap { meter.devices[$0] == nil ? nil : $0 } ?? "" },
                        set: { meter.select($0) }
                    )) {
                        Text("自动选择").tag("")
                        ForEach(meter.deviceIDs, id: \.self) { id in
                            Text(meter.devices[id]?.name ?? id).tag(id)
                        }
                    }
                }
                let display = meter.displayed
                if meter.preferred == nil, !display.name.isEmpty {
                    Text(display.name).font(.caption).foregroundStyle(.secondary)
                }
                let columns = expanded
                    ? [GridItem(.adaptive(minimum: 240), spacing: 14, alignment: .top)]
                    : [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
                LazyVGrid(columns: columns, alignment: .leading, spacing: expanded ? 14 : 8) {
                    ForEach(metricOrder, id: \.self) { index in
                        if expanded {
                            Button { meter.showDetail(index) } label: {
                                MetricCard(index: index, display: display, expanded: true)
                            }
                            .buttonStyle(.plain)
                            .disabled(meter.selection.isEmpty)
                            .help("查看" + titles[index] + "详情")
                        } else {
                            MetricCard(index: index, display: display, expanded: false)
                        }
                    }
                }
                if !meter.cloudStatus.isEmpty && meter.cloudStatus != display.detail {
                    Text(meter.cloudStatus).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Text(display.detail).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button { Task { await meter.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(meter.busy).help("刷新")
                }
            }
            Divider()
            HStack {
                if let url = server(meter.address) { Link("设备网页", destination: url) }
                Spacer()
                Button("退出") { NSApp.terminate(nil) }
            }.font(.caption)
        }
        .padding(expanded ? 24 : 16)
        .frame(width: expanded ? nil : 330)
        .frame(maxWidth: expanded ? .infinity : nil, alignment: .leading)
    }
}

@MainActor
final class MainWindow: ObservableObject {
    private var controller: NSWindowController?

    func open(meter: Meter) {
        if controller == nil {
            let content = NSHostingView(rootView: DashboardWindow(meter: meter))
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 860, height: 660),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Daikin Air"
            window.contentView = content
            window.contentMinSize = NSSize(width: 550, height: 390)
            window.isReleasedWhenClosed = false
            window.center()
            window.setFrameAutosaveName("DaikinAirMainWindow")
            controller = NSWindowController(window: window)
        }
        NSApp.activate(ignoringOtherApps: true)
        controller?.showWindow(nil)
        controller?.window?.makeKeyAndOrderFront(nil)
    }
}

@main struct DaikinAir: App {
    @StateObject private var meter: Meter
    @StateObject private var mainWindow = MainWindow()
    @StateObject private var notch: NotchDisplay

    init() {
        CloudSettings.loadSessionInput()
        let meter = Meter()
        let notch = NotchDisplay()
        _meter = StateObject(wrappedValue: meter)
        _notch = StateObject(wrappedValue: notch)
        Task { @MainActor in notch.connect(meter) }
    }
    var body: some Scene {
        MenuBarExtra {
            Panel(meter: meter, openMainWindow: { mainWindow.open(meter: meter) })
        } label: {
            MenuReadingImage(choice: meter.menuReading, display: meter.displayed)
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

    var body: some View {
        ScrollView {
            Panel(meter: meter, expanded: true)
        }
        .sheet(item: $meter.detail) { target in
            MetricDetail(meter: meter, target: target)
        }
    }
}

@MainActor
private final class DetailOptions: ObservableObject {
    @Published var range = HistoryRange.hours
    @Published var focus: HistoryPoint?
    @Published var points: [HistoryPoint] = []
}

private struct MetricDetail: View {
    @ObservedObject var meter: Meter
    let target: MetricDetailTarget
    @StateObject private var options = DetailOptions()
    @Environment(\.dismiss) private var dismiss

    private var index: Int { target.metric }
    private var title: String { index == 0 ? "二氧化碳 CO₂" : titles[index] }
    private var display: DeviceDisplay { meter.devices[target.device] ?? DeviceDisplay(name: "") }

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
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(display.readings[index].text).font(.system(size: 32, weight: .semibold, design: .rounded))
                    .foregroundStyle(display.stale ? .secondary : .primary)
                    .monospacedDigit()
                Text(display.detail).font(.caption).foregroundStyle(.secondary)
            }
            Picker("时间范围", selection: $options.range) {
                ForEach(HistoryRange.allCases) { range in
                    Text(range.rawValue).tag(range)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .onChange(of: options.range) { _ in
                options.focus = nil
                loadPoints()
            }

            if points.isEmpty {
                VStack(spacing: 7) {
                    Image(systemName: "chart.xyaxis.line").font(.title2)
                    Text("暂无记录")
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 230)
            } else {
                historyChart(points)
                statistics(points)
            }
        }
        .padding(24)
        .frame(width: 620)
        .onAppear(perform: loadPoints)
        .onChange(of: meter.historyRevision) { _ in loadPoints() }
    }

    private func loadPoints() {
        options.points = meter.points(for: target, range: options.range)
    }

    private func historyChart(_ points: [HistoryPoint]) -> some View {
        let now = Date()
        let range = options.range
        let segments = points.reduce(into: [[HistoryPoint]]()) { sections, point in
            if let previous = sections.last?.last,
               point.id.timeIntervalSince(previous.id) <= Double(range.resolution) * 1.5 {
                sections[sections.count - 1].append(point)
            } else {
                sections.append([point])
            }
        }
        return Chart {
            ForEach(points) { point in
                if point.minimum < point.maximum {
                    RuleMark(x: .value("时间", point.id), yStart: .value("最低", point.minimum),
                             yEnd: .value("最高", point.maximum))
                        .foregroundStyle(.teal.opacity(0.24))
                }
                PointMark(x: .value("时间", point.id), y: .value(units[index], point.average))
                    .foregroundStyle(.teal)
                    .symbolSize(12)
            }
            ForEach(segments.indices, id: \.self) { section in
                ForEach(segments[section]) { point in
                    LineMark(x: .value("时间", point.id), y: .value(units[index], point.average),
                             series: .value("时段", section))
                        .foregroundStyle(.teal)
                }
            }
            if let point = options.focus {
                RuleMark(x: .value("时间", point.id))
                    .foregroundStyle(.secondary.opacity(0.45))
                    .annotation(position: .top) {
                        Text(point.id.formatted(date: .abbreviated, time: .shortened) + " · " + format(point.average))
                            .font(.caption.monospacedDigit())
                            .padding(5)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
                    }
            }
        }
        .chartXScale(domain: now.addingTimeInterval(-range.duration)...now)
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) {
                AxisGridLine(stroke: StrokeStyle(dash: [2, 3]))
                if range == .hours || range == .day {
                    AxisValueLabel(format: .dateTime.hour().minute())
                } else {
                    AxisValueLabel(format: .dateTime.month().day())
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geometry in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let location):
                            let x = location.x - geometry[proxy.plotAreaFrame].minX
                            guard let time: Date = proxy.value(atX: x) else { return }
                            options.focus = points.min {
                                abs($0.id.timeIntervalSince(time)) < abs($1.id.timeIntervalSince(time))
                            }
                        case .ended:
                            options.focus = nil
                        }
                    }
            }
        }
        .frame(height: 230)
    }

    private func statistics(_ points: [HistoryPoint]) -> some View {
        let count = points.reduce(0) { $0 + $1.count }
        let average = points.reduce(0.0) { $0 + $1.average * Double($1.count) } / Double(count)
        return HStack {
            statistic("最低", points.map(\.minimum).min().map(format) ?? "—")
            statistic("平均", format(average))
            statistic("最高", points.map(\.maximum).max().map(format) ?? "—")
            statistic("采样数", String(count))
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
