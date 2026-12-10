import Foundation
import OSLog

private let cloudLog = Logger(subsystem: "local.daikin.air.ha-menu", category: "IoTCloud")

enum CloudNode: String, Codable, CaseIterable, Identifiable, Hashable {
    case china
    case us

    var id: Self { self }

    var menuTitle: String {
        switch self {
        case .china: return "China · 中国"
        case .us: return "US · 美国"
        }
    }

    var shortTitle: String {
        switch self {
        case .china: return L10n.t("中国节点", "China Node")
        case .us: return L10n.t("美国节点", "US Node")
        }
    }

    var badgeTitle: String {
        switch self {
        case .china: return L10n.t("中国", "CN")
        case .us: return L10n.t("美国", "US")
        }
    }

    var websocketURL: URL {
        switch self {
        case .china: return URL(string: "wss://mqtt.fjrcn.cn/mqtt")!
        case .us: return URL(string: "wss://mqtt.fjrcn.com/mqtt")!
        }
    }

    var webURL: URL {
        switch self {
        case .china: return URL(string: "https://mqtt.fjrcn.cn/")!
        case .us: return URL(string: "https://mqtt.fjrcn.com/")!
        }
    }
}

struct CloudAccount: Identifiable, Codable, Equatable, Hashable {
    let id: String
    var username: String
    var node: CloudNode

    init(username: String, node: CloudNode) {
        self.username = username
        self.node = node
        self.id = "\(node.rawValue):\(username)"
    }

    nonisolated var prefix: String {
        let scope = username.utf8.map { String(format: "%02x", $0) }.joined()
        return "phicomm/v2/u_\(scope)"
    }
}

@MainActor
enum CloudSessionStore {
    private static var passwords: [String: String] = [:]
    private(set) static var initialAccounts: [CloudAccount] = []

    static func loadSessionInput() {
        guard CommandLine.arguments.contains("--mqtt-stdin"),
              let username = readLine()?.trimmingCharacters(in: .whitespacesAndNewlines),
              let password = readLine(),
              !username.isEmpty, !password.isEmpty else { return }
        let node: CloudNode = CommandLine.arguments.contains("--mqtt-us") ? .us : .china
        let account = CloudAccount(username: username, node: node)
        passwords[account.id] = password
        if !initialAccounts.contains(where: { $0.id == account.id }) {
            initialAccounts.append(account)
        }
        UserDefaults.standard.set(username, forKey: "lastCloudUsername")
    }

    static func password(for accountID: String) -> String? {
        passwords[accountID]
    }

    static func setPassword(_ password: String, for accountID: String) {
        passwords[accountID] = password
    }

    static func removePassword(for accountID: String) {
        passwords.removeValue(forKey: accountID)
    }
}

enum CloudFailure: Error {
    case malformed, timeout, credentials, subscription

    var label: String {
        switch self {
        case .timeout: return L10n.t("IoTCloud · 等待读数超时", "IoTCloud · Reading timed out")
        case .credentials: return L10n.t("IoTCloud · 请检查 MQTT 账号和密码", "IoTCloud · Check MQTT username & password")
        case .subscription: return L10n.t("IoTCloud · 无权发现设备，请检查账号权限", "IoTCloud · Permission denied for discovery")
        case .malformed: return L10n.t("IoTCloud · 无法读取设备数据", "IoTCloud · Invalid device payload")
        }
    }
}

private func mqttString(_ string: String) -> Data {
    let bytes = Data(string.utf8)
    return Data([UInt8(bytes.count >> 8), UInt8(truncatingIfNeeded: bytes.count)]) + bytes
}

private func mqttPacket(_ header: UInt8, _ body: Data) -> Data {
    var bytes = Data([header])
    var size = body.count
    repeat {
        let digit = UInt8(size % 128)
        size /= 128
        bytes.append(digit | (size > 0 ? 128 : 0))
    } while size > 0
    return bytes + body
}

struct MQTTReader {
    var buffer = Data()

    mutating func packet() throws -> (UInt8, Data)? {
        let prefix = Array(buffer.prefix(5))
        guard prefix.count >= 2 else { return nil }
        var length = 0
        for index in 1..<prefix.count {
            length |= Int(prefix[index] & 127) << ((index - 1) * 7)
            guard length <= 1_048_576 else { throw CloudFailure.malformed }
            if prefix[index] & 128 != 0 {
                if index == 4 { throw CloudFailure.malformed }
                continue
            }
            let headerSize = index + 1
            guard buffer.count >= headerSize + length else { return nil }
            let body = Data(buffer.dropFirst(headerSize).prefix(length))
            buffer = Data(buffer.dropFirst(headerSize + length))
            return (prefix[0], body)
        }
        return nil
    }

    mutating func next(_ socket: URLSessionWebSocketTask) async throws -> (UInt8, Data) {
        while true {
            if let packet = try packet() { return packet }
            guard case let .data(data) = try await socket.receive() else { throw CloudFailure.malformed }
            buffer.append(data)
        }
    }
}

func deviceID(_ input: String?) -> String? {
    let id = input?.lowercased().filter { $0 != ":" && $0 != "-" } ?? ""
    return id.range(of: "^[0-9a-f]{12}$", options: .regularExpression) == nil ? nil : id
}

struct CloudDevice {
    var name = ""
    var online: Bool?
    var readings: [Reading]?
    var fresh = false
    var binary: Bool?
    var requestID: String?
    var subscriptionDenied = false

    mutating func acceptName(from object: [String: Any]) {
        let state = object["data"] as? [String: Any] ?? object
        if let name = state["name"] as? String {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { self.name = trimmed }
        }
    }

    mutating func acceptSnapshot(_ values: [Reading], fresh: Bool) {
        if self.fresh && !fresh { return }
        readings = values
        self.fresh = fresh
    }
}

struct CloudDiscovery {
    let prefix: String
    var devices: [String: CloudDevice] = [:]

    mutating func receive(_ header: UInt8, _ body: Data) throws -> String? {
        guard header >> 4 == 3 else { return nil }
        guard body.count >= 2 else { throw CloudFailure.malformed }
        let length = Int(body[0]) * 256 + Int(body[1])
        let payloadOffset = length + 2 + (header & 6 == 0 ? 0 : 2)
        guard payloadOffset <= body.count,
              let topic = String(data: body.dropFirst(2).prefix(length), encoding: .utf8) else {
            throw CloudFailure.malformed
        }
        guard topic.hasPrefix(prefix + "/") else { return nil }
        let parts = topic.dropFirst(prefix.count + 1).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count >= 2, let id = deviceID(String(parts[1])) else { return nil }
        let payload = Data(body.dropFirst(payloadOffset))
        if parts.count == 2, parts[0] == "discovery",
           let decoded = decodeDeviceObject(payload),
           let model = decoded.object["model"] as? String,
           model.lowercased().hasPrefix("daikin") || model.lowercased().hasPrefix("bry88") {
            var device = devices[id] ?? CloudDevice()
            device.binary = decoded.binary
            device.acceptName(from: decoded.object)
            devices[id] = device
            return id
        }
        guard parts.count == 3, parts[0] == "daikin" else { return nil }
        var device = devices[id] ?? CloudDevice()
        switch parts[2] {
        case "availability":
            if payload == Data("offline".utf8) {
                device.online = false
                device.fresh = false
            } else if payload == Data("online".utf8) {
                device.online = true
            }
        case "state":
            if let decoded = decodeDeviceObject(payload) {
                device.binary = decoded.binary
                device.acceptName(from: decoded.object)
                if let values = readingsFromObject(decoded.object) {
                    let live = header & 1 == 0
                    if live { device.online = true }
                    device.acceptSnapshot(values, fresh: live)
                }
            }
        case "result":
            guard let requestID = device.requestID,
                  let decoded = decodeDeviceObject(payload),
                  decoded.object["request_id"] as? String == requestID,
                  decoded.object["code"] as? String == "ok" else { return nil }
            device.acceptName(from: decoded.object)
            if let values = readingsFromObject(decoded.object) {
                device.online = true
                device.acceptSnapshot(values, fresh: true)
            }
        default:
            return nil
        }
        devices[id] = device
        return id
    }
}

func cloudDevices(_ account: CloudAccount, password: String) async throws -> [String: CloudDevice] {
    let url = account.node.websocketURL
    let socket = URLSession.shared.webSocketTask(with: url, protocols: ["mqtt"])
    socket.maximumMessageSize = 1_048_576
    socket.resume()
    let expires = ContinuousClock.now + .seconds(8)
    let deadline = Task {
        try await Task.sleep(for: .seconds(8))
        socket.cancel(with: .goingAway, reason: nil)
    }
    defer {
        deadline.cancel()
        socket.cancel(with: .normalClosure, reason: nil)
    }

    var reader = MQTTReader()
    var discovery = CloudDiscovery(prefix: account.prefix)
    var subscribed = false
    var nextPacketID: UInt16 = 1
    var subscriptions: [UInt16: String] = [:]
    var requested = Set<String>()

    func packetID() -> (UInt16, Data) {
        let id = nextPacketID
        nextPacketID = id == .max ? 1 : id + 1
        return (id, Data([UInt8(id >> 8), UInt8(truncatingIfNeeded: id)]))
    }

    do {
        let clientID = "daikinair-" + UUID().uuidString.prefix(12)
        let login = mqttString("MQTT") + Data([4, 0xc2, 0, 15])
            + mqttString(clientID) + mqttString(account.username) + mqttString(password)
        try await socket.send(.data(mqttPacket(0x10, login)))
        let (ack, response) = try await reader.next(socket)
        guard ack == 0x20, response.count == 2 else { throw CloudFailure.malformed }
        guard response[1] == 0 else { throw CloudFailure.credentials }

        let (discoveryID, discoveryPacket) = packetID()
        try await socket.send(.data(mqttPacket(
            0x82, discoveryPacket + mqttString(account.prefix + "/discovery/+") + Data([0])
        )))
        while true {
            let (header, body) = try await reader.next(socket)
            if header == 0x90 {
                guard body.count == 3 else { throw CloudFailure.malformed }
                let packet = UInt16(body[0]) << 8 | UInt16(body[1])
                if packet == discoveryID {
                    guard body[2] == 0 else { throw CloudFailure.subscription }
                    subscribed = true
                } else if let id = subscriptions.removeValue(forKey: packet),
                          var device = discovery.devices[id] {
                    guard body[2] == 0 else {
                        device.subscriptionDenied = true
                        discovery.devices[id] = device
                        continue
                    }
                    if let binary = device.binary {
                        let requestID = String(UUID().uuidString.prefix(12))
                        device.requestID = requestID
                        discovery.devices[id] = device
                        let (_, identifier) = packetID()
                        let topic = account.prefix + "/daikin/" + id + "/command"
                        let query = statusQuery(requestID, binary: binary)
                        try await socket.send(.data(mqttPacket(0x32, mqttString(topic) + identifier + query)))
                    }
                }
            } else if let id = try discovery.receive(header, body), requested.insert(id).inserted {
                let (packet, identifier) = packetID()
                subscriptions[packet] = id
                let topic = account.prefix + "/daikin/" + id + "/#"
                try await socket.send(.data(mqttPacket(0x82, identifier + mqttString(topic) + Data([0]))))
            }
            if subscribed,
               !discovery.devices.isEmpty,
               subscriptions.isEmpty,
               discovery.devices.values.allSatisfy({ $0.fresh || $0.online == false || $0.subscriptionDenied }) {
                return discovery.devices
            }
        }
    } catch {
        if socket.closeCode == .goingAway || ContinuousClock.now >= expires {
            if subscribed {
                let devices = discovery.devices
                let readable = devices.values.filter { $0.readings?.contains { $0.number != nil } == true }.count
                let denied = devices.values.filter(\.subscriptionDenied).count
                cloudLog.info("MQTT refresh: \(devices.count, privacy: .public) discovered, \(readable, privacy: .public) with readings, \(denied, privacy: .public) subscriptions refused")
                return devices
            }
            throw CloudFailure.timeout
        }
        throw error
    }
}

func statusQuery(_ id: String, binary: Bool) -> Data {
    if binary {
        var bytes = Data([0x83])
        for field in ["request_id", id, "action", "status.get", "params"] {
            bytes.append(0xa0 | UInt8(field.utf8.count))
            bytes.append(contentsOf: field.utf8)
        }
        bytes.append(0x80)
        return bytes
    }
    return Data(#"{"request_id":"\#(id)","action":"status.get","params":{}}"#.utf8)
}

func decodeDeviceObject(_ data: Data) -> (object: [String: Any], binary: Bool)? {
    if let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
        return (json, false)
    }
    var reader = MessagePackReader(bytes: Array(data))
    if let value = (try? reader.value(depth: 0)) as? [String: Any], reader.offset == data.count {
        return (value, true)
    }
    return nil
}

private struct MessagePackReader {
    let bytes: [UInt8]
    var offset = 0

    mutating func read(_ count: Int) throws -> ArraySlice<UInt8> {
        guard count <= bytes.count - offset else { throw CloudFailure.malformed }
        defer { offset += count }
        return bytes[offset..<(offset + count)]
    }

    mutating func unsigned(_ count: Int) throws -> UInt64 {
        try read(count).reduce(0) { ($0 << 8) | UInt64($1) }
    }

    mutating func value(depth: Int) throws -> Any {
        guard depth < 32 else { throw CloudFailure.malformed }
        let tag = try Int(unsigned(1))
        switch tag {
        case 0...0x7f: return tag
        case 0xe0...0xff: return tag - 256
        case 0x80...0x8f: return try map(tag & 15, depth)
        case 0x90...0x9f: return try array(tag & 15, depth)
        case 0xa0...0xbf: return try string(tag & 31)
        case 0xc0: return NSNull()
        case 0xc2: return false
        case 0xc3: return true
        case 0xc4...0xc6:
            let count = try Int(unsigned(1 << (tag - 0xc4)))
            return try Data(read(count))
        case 0xca: return Double(Float(bitPattern: try UInt32(unsigned(4))))
        case 0xcb: return Double(bitPattern: try unsigned(8))
        case 0xcc...0xcf: return try unsigned(1 << (tag - 0xcc))
        case 0xd0: return try Int8(bitPattern: UInt8(unsigned(1)))
        case 0xd1: return try Int16(bitPattern: UInt16(unsigned(2)))
        case 0xd2: return try Int32(bitPattern: UInt32(unsigned(4)))
        case 0xd3: return try Int64(bitPattern: unsigned(8))
        case 0xd9...0xdb:
            let count = try Int(unsigned(1 << (tag - 0xd9)))
            return try string(count)
        case 0xdc, 0xdd:
            let count = try Int(unsigned(tag == 0xdc ? 2 : 4))
            return try array(count, depth)
        case 0xde, 0xdf:
            let count = try Int(unsigned(tag == 0xde ? 2 : 4))
            return try map(count, depth)
        default: throw CloudFailure.malformed
        }
    }

    mutating func string(_ count: Int) throws -> String {
        guard let text = String(bytes: try read(count), encoding: .utf8) else { throw CloudFailure.malformed }
        return text
    }

    mutating func array(_ count: Int, _ depth: Int) throws -> [Any] {
        guard count <= bytes.count - offset else { throw CloudFailure.malformed }
        return try (0..<count).map { _ in try value(depth: depth + 1) }
    }

    mutating func map(_ count: Int, _ depth: Int) throws -> [String: Any] {
        guard count <= (bytes.count - offset) / 2 else { throw CloudFailure.malformed }
        var result: [String: Any] = [:]
        for _ in 0..<count {
            guard let key = try value(depth: depth + 1) as? String else { throw CloudFailure.malformed }
            result[key] = try value(depth: depth + 1)
        }
        return result
    }
}
