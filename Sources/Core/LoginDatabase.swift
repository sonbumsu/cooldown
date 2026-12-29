import Foundation
import SQLite3

/// PlayCover가 게임의 로그인 정보를 저장하는 파일(PlayChain/<번들 ID>.db)을 정리한다.
///
/// PlayTools는 같은 항목을 다시 저장할 때 바꾸지 않고 줄을 추가한다. 기본 키에 들어 있는 agrp가 비어 있으면(NULL)
/// SQLite가 서로 다른 줄로 보기 때문이다. 읽을 때는 맨 처음 줄이 나와서, 게임이 만료된 로그인 정보를 쓰게 된다.
/// 그래서 최신 줄만 남기고, 앞으로 저장할 때 옛 줄을 지우는 트리거를 파일 안에 넣는다.
/// 로그인 정보의 내용은 읽지 않는다.
enum LoginDatabase {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { "로그인 정보 파일을 다루지 못했어요 (\(message))." }
    }

    /// 비밀번호를 담는 표와, 같은 항목인지 가르는 열
    private static let tables = [
        (name: "genp", keys: ["agrp", "acct", "svce"]),
        (name: "inet", keys: ["agrp", "acct", "atyp", "path", "port", "ptcl", "sdmn", "srvr"]),
    ]

    private static func trigger(_ table: String) -> String { "cooldown_keep_latest_\(table)" }

    static func isEnabled(at url: URL) -> Bool {
        let names = tables.map { "'\(trigger($0.name))'" }.joined(separator: ",")
        let count = try? open(url, flags: SQLITE_OPEN_READONLY) {
            try int($0, "SELECT count(*) FROM sqlite_master WHERE type = 'trigger' AND name IN (\(names))")
        }
        return count == tables.count
    }

    /// 중복을 정리하고 트리거를 넣는다. 지운 줄 수를 돌려준다. 중간에 실패하면 아무것도 바뀌지 않는다.
    @discardableResult
    static func enable(at url: URL) throws -> Int {
        try transaction(url) { db in
            var removed = 0
            for (table, keys) in tables {
                try run(db, """
                    DELETE FROM \(table) WHERE rowid NOT IN
                    (SELECT max(rowid) FROM \(table) GROUP BY \(keys.joined(separator: ", ")))
                    """)
                removed += Int(sqlite3_changes(db))
                let same = keys.map { "\($0) IS NEW.\($0)" }.joined(separator: " AND ")
                try run(db, """
                    CREATE TRIGGER IF NOT EXISTS \(trigger(table)) BEFORE INSERT ON \(table)
                    BEGIN DELETE FROM \(table) WHERE \(same); END
                    """)
            }
            return removed
        }
    }

    static func disable(at url: URL) throws {
        try transaction(url) { db in
            for (table, _) in tables { try run(db, "DROP TRIGGER IF EXISTS \(trigger(table))") }
        }
    }

    // MARK: - SQLite

    private static func transaction<T>(_ url: URL, _ body: (OpaquePointer) throws -> T) throws -> T {
        try open(url, flags: SQLITE_OPEN_READWRITE) { db in
            try run(db, "BEGIN IMMEDIATE")
            do {
                let result = try body(db)
                try run(db, "COMMIT")
                return result
            } catch {
                try? run(db, "ROLLBACK")
                throw error
            }
        }
    }

    /// 파일이 없으면 만들지 않고 실패한다.
    private static func open<T>(_ url: URL, flags: Int32, _ body: (OpaquePointer) throws -> T) throws -> T {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, flags, nil) == SQLITE_OK, let db else {
            throw Failure(message: "열 수 없음")
        }
        return try body(db)
    }

    private static func run(_ db: OpaquePointer, _ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw Failure(message: String(cString: sqlite3_errmsg(db)))
        }
    }

    private static func int(_ db: OpaquePointer, _ sql: String) throws -> Int {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, sqlite3_step(statement) == SQLITE_ROW else {
            throw Failure(message: String(cString: sqlite3_errmsg(db)))
        }
        return Int(sqlite3_column_int64(statement, 0))
    }
}
