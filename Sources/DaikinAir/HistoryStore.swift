import Foundation
import SQLite3

enum HistoryRange: String, CaseIterable, Identifiable {
    case day = "24h"
    case week = "7天"
    case month = "30天"
    case halfYear = "6个月"
    case all = "全部"

    var id: Self { self }

    var localizedTitle: String {
        switch self {
        case .day: return "24h"
        case .week: return L10n.t("7天", "7D")
        case .month: return L10n.t("30天", "30D")
        case .halfYear: return L10n.t("6个月", "6M")
        case .all: return L10n.t("全部", "All")
        }
    }

    var duration: TimeInterval? {
        switch self {
        case .day: return 86_400
        case .week: return 7 * 86_400
        case .month: return 30 * 86_400
        case .halfYear: return 182 * 86_400
        case .all: return nil
        }
    }

    func resolution(for span: TimeInterval) -> Int64 {
        switch self {
        case .day: return 300
        case .week: return 1_800
        case .month: return 7_200
        case .halfYear: return 43_200
        case .all:
            if span <= 2 * 86_400 { return 300 }
            if span <= 14 * 86_400 { return 1_800 }
            if span <= 60 * 86_400 { return 7_200 }
            if span <= 240 * 86_400 { return 43_200 }
            return 86_400
        }
    }
}

struct HistoryPoint: Identifiable {
    var id: Date
    var average: Double
    var minimum: Double
    var maximum: Double
    var count: Int
}

final class HistoryStore {
    private let database: OpaquePointer

    init?(url: URL? = nil) {
        let fm = FileManager.default
        let file: URL
        if let url {
            file = url
        } else {
            let skylightDir = URL.applicationSupportDirectory.appendingPathComponent("Skylight", isDirectory: true)
            let skylightDB = skylightDir.appendingPathComponent("history.sqlite")
            let legacyDB = URL.applicationSupportDirectory
                .appendingPathComponent("Daikin Air", isDirectory: true)
                .appendingPathComponent("history.sqlite")
            if !fm.fileExists(atPath: skylightDB.path), fm.fileExists(atPath: legacyDB.path) {
                try? fm.createDirectory(at: skylightDir, withIntermediateDirectories: true,
                                        attributes: [.posixPermissions: 0o700])
                try? fm.copyItem(at: legacyDB, to: skylightDB)
            }
            file = skylightDB
        }
        do {
            try fm.createDirectory(at: file.deletingLastPathComponent(),
                                   withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              let handle else {
            if let handle { sqlite3_close(handle) }
            return nil
        }
        let schema = """
            CREATE TABLE IF NOT EXISTS measurements(
                device TEXT NOT NULL, metric INTEGER NOT NULL, bucket INTEGER NOT NULL,
                total REAL NOT NULL, low REAL NOT NULL, high REAL NOT NULL, count INTEGER NOT NULL,
                PRIMARY KEY(device, metric, bucket)
            ) WITHOUT ROWID
            """
        guard sqlite3_exec(handle, schema, nil, nil, nil) == SQLITE_OK else {
            sqlite3_close(handle)
            return nil
        }
        _ = sqlite3_exec(handle, "PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;", nil, nil, nil)
        database = handle
        sqlite3_busy_timeout(database, 500)
    }

    deinit { sqlite3_close(database) }

    func record(_ samples: [String: [Reading]], at time: Date = Date()) {
        guard !samples.isEmpty else { return }
        let sql = """
            INSERT INTO measurements VALUES(?1, ?2, ?3, ?4, ?4, ?4, 1)
            ON CONFLICT(device, metric, bucket) DO UPDATE SET
                total = total + excluded.total, low = min(low, excluded.low),
                high = max(high, excluded.high), count = count + 1
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { return }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_exec(database, "BEGIN IMMEDIATE", nil, nil, nil) == SQLITE_OK else { return }
        let bucket = Int64(time.timeIntervalSince1970) / 300 * 300
        for (device, readings) in samples {
            for (index, reading) in readings.enumerated() {
                guard let value = reading.number, value.isFinite else { continue }
                bind(device, to: statement)
                sqlite3_bind_int(statement, 2, Int32(index))
                sqlite3_bind_int64(statement, 3, bucket)
                sqlite3_bind_double(statement, 4, value)
                if sqlite3_step(statement) != SQLITE_DONE {
                    sqlite3_exec(database, "ROLLBACK", nil, nil, nil)
                    return
                }
                sqlite3_reset(statement)
            }
        }
        if sqlite3_exec(database, "COMMIT", nil, nil, nil) != SQLITE_OK {
            sqlite3_exec(database, "ROLLBACK", nil, nil, nil)
        }
    }

    private func earliestBucket(device: String, metric: Int) -> Int64? {
        let sql = "SELECT MIN(bucket) FROM measurements WHERE device = ?1 AND metric = ?2"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { return nil }
        defer { sqlite3_finalize(statement) }
        bind(device, to: statement)
        sqlite3_bind_int(statement, 2, Int32(metric))
        guard sqlite3_step(statement) == SQLITE_ROW,
              sqlite3_column_type(statement, 0) != SQLITE_NULL else { return nil }
        return sqlite3_column_int64(statement, 0)
    }

    func points(device: String, metric: Int, range: HistoryRange, now: Date = Date()) -> [HistoryPoint] {
        let nowSec = now.timeIntervalSince1970
        let startBucket: Int64
        let span: TimeInterval
        if let duration = range.duration {
            startBucket = Int64(nowSec - duration) / 300 * 300
            span = duration
        } else if let earliest = earliestBucket(device: device, metric: metric) {
            startBucket = earliest
            span = max(3600, nowSec - Double(earliest))
        } else {
            startBucket = 0
            span = 86_400
        }
        let resolution = range.resolution(for: span)

        let sql = """
            SELECT bucket / ?4 * ?4 AS period, SUM(total) / SUM(count), MIN(low), MAX(high), SUM(count)
            FROM measurements WHERE device = ?1 AND metric = ?2 AND bucket >= ?3
            GROUP BY period ORDER BY period
            """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement else { return [] }
        defer { sqlite3_finalize(statement) }
        bind(device, to: statement)
        sqlite3_bind_int(statement, 2, Int32(metric))
        sqlite3_bind_int64(statement, 3, startBucket)
        sqlite3_bind_int64(statement, 4, resolution)
        var points: [HistoryPoint] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            points.append(HistoryPoint(
                id: Date(timeIntervalSince1970: Double(sqlite3_column_int64(statement, 0))),
                average: sqlite3_column_double(statement, 1),
                minimum: sqlite3_column_double(statement, 2),
                maximum: sqlite3_column_double(statement, 3),
                count: Int(sqlite3_column_int64(statement, 4))
            ))
        }
        return points
    }

    private func bind(_ device: String, to statement: OpaquePointer) {
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        sqlite3_bind_text(statement, 1, device, -1, transient)
    }
}
