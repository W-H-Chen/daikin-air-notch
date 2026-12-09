import Foundation
import SQLite3

enum HistoryRange: String, CaseIterable, Identifiable {
    case hours = "2 小时"
    case day = "24 小时"
    case week = "7 天"
    case month = "30 天"
    case year = "1 年"

    var id: Self { self }
    var duration: TimeInterval {
        switch self {
        case .hours: return 7200
        case .day: return 86400
        case .week: return 604800
        case .month: return 2592000
        case .year: return 31536000
        }
    }

    var resolution: Int64 {
        switch self {
        case .hours, .day: return 300
        case .week: return 3600
        case .month: return 14400
        case .year: return 86400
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
        let file = url ?? URL.applicationSupportDirectory
            .appendingPathComponent("Daikin Air", isDirectory: true)
            .appendingPathComponent("history.sqlite")
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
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
        database = handle
        sqlite3_busy_timeout(database, 500)
        let expiry = Int64(Date().timeIntervalSince1970 - HistoryRange.year.duration - 86400)
        sqlite3_exec(database, "DELETE FROM measurements WHERE bucket < \(expiry)", nil, nil, nil)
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

    func points(device: String, metric: Int, range: HistoryRange, now: Date = Date()) -> [HistoryPoint] {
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
        sqlite3_bind_int64(statement, 3, Int64(now.timeIntervalSince1970 - range.duration) / 300 * 300)
        sqlite3_bind_int64(statement, 4, range.resolution)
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
