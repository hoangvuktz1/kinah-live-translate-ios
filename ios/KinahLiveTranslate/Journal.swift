import Foundation
import SQLite3

struct Caption: Identifiable, Codable, Equatable {
    let id: Int
    let start: Int64
    var end: Int64
    var revision = 1
    var stage = 0
    var partial = ""
    var raw = ""
    var sense = ""
    var corrected = ""
    var chinese = ""
    var fast = ""
    var hy = ""
    var vietnamese = ""
    var reason = ""
    var review = false
    var pending = false
    var status: String {
        if raw.isEmpty { return "[Không nghe rõ]" }
        if review { return "[Bản dịch chưa chắc chắn]" }
        if pending { return "[Chưa hiệu chỉnh]" }
        return stage == 3 ? "Đã hiệu chỉnh" : ""
    }
}

struct Lecture: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var subject: String
    var began = Date()
    var samples: Int64 = 0
    var notices = [String]()
    var stopped = false
    var exported = false
    var file = ""
    var duration: String { clockText(samples) }
}

func clockText(_ samples: Int64) -> String {
    let t = Int(samples / 16000)
    return String(format: "%02d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
}

enum StoreError: Error { case database, empty, duplicate }

/// Owned exclusively by a serial disk queue. Each segment is one autocommit
/// transaction. Rank prevents delayed drafts and late fast translations from
/// replacing a completed revision, even after restarting the app.
final class Journal {
    private var db: OpaquePointer?
    let folder: URL
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(root: URL, documents: URL) throws {
        folder = documents.appendingPathComponent("Lectures")
        let dir = root.appendingPathComponent("Journal")
        for location in [dir, folder] {
            try FileManager.default.createDirectory(at: location, withIntermediateDirectories: true)
            #if os(iOS)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
                                                  ofItemAtPath: location.path)
            #endif
        }
        let path = dir.appendingPathComponent("lectures.sqlite").path
        var flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE
        #if os(iOS)
        flags |= SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION
        #endif
        guard sqlite3_open_v2(path, &db, flags, nil) == SQLITE_OK else { throw StoreError.database }
        sqlite3_busy_timeout(db, 2000)
        try exec("""
        PRAGMA journal_mode=WAL;
        PRAGMA synchronous=FULL;
        PRAGMA foreign_keys=ON;
        CREATE TABLE IF NOT EXISTS lectures(id TEXT PRIMARY KEY, json TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS lines(
          lecture TEXT REFERENCES lectures(id) ON DELETE CASCADE, n INTEGER,
          revision INTEGER, stage INTEGER, json TEXT NOT NULL, PRIMARY KEY(lecture,n));
        """)
    }

    deinit { sqlite3_close(db) }

    private func exec(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw StoreError.database }
    }

    private func query(_ sql: String, _ values: [String], row: (Data) throws -> Void = { _ in }) throws {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { throw StoreError.database }
        defer { sqlite3_finalize(s) }
        for (i,value) in values.enumerated() {
            guard sqlite3_bind_text(s, Int32(i+1), value, -1, transient) == SQLITE_OK else { throw StoreError.database }
        }
        while true {
            switch sqlite3_step(s) {
            case SQLITE_DONE: return
            case SQLITE_ROW:
                guard let ptr = sqlite3_column_text(s, 0) else { throw StoreError.database }
                try row(Data(bytes: ptr, count: Int(sqlite3_column_bytes(s, 0))))
            default: throw StoreError.database
            }
        }
    }

    private func json<T: Encodable>(_ value: T) throws -> String {
        try String(decoding: JSONEncoder().encode(value), as: UTF8.self)
    }

    func save(_ item: Lecture) throws {
        try query("INSERT INTO lectures VALUES(?,?) ON CONFLICT(id) DO UPDATE SET json=excluded.json",
                  [item.id, try json(item)])
    }

    func save(_ item: Lecture, _ line: Caption) throws {
        try query("""
        INSERT INTO lines VALUES (?,?,?,?,?) ON CONFLICT(lecture,n) DO UPDATE SET
        revision=excluded.revision, stage=excluded.stage, json=excluded.json
        WHERE excluded.revision>lines.revision OR
          (excluded.revision=lines.revision AND excluded.stage>lines.stage)
        """, [item.id, String(line.id), String(line.revision), String(line.stage), try json(line)])
    }

    func list() throws -> [Lecture] {
        var result = [Lecture]()
        try query("SELECT json FROM lectures ORDER BY rowid DESC", []) {
            result.append(try JSONDecoder().decode(Lecture.self, from: $0))
        }
        return result
    }

    func lines(_ item: Lecture) throws -> [Caption] {
        var result = [Caption]()
        try query("SELECT json FROM lines WHERE lecture=? ORDER BY n", [item.id]) {
            result.append(try JSONDecoder().decode(Caption.self, from: $0))
        }
        return result
    }

    func delete(_ item: Lecture) throws {
        if let url = document(item) { try FileManager.default.removeItem(at: url) }
        try query("DELETE FROM lectures WHERE id=?", [item.id])
    }

    func document(_ item: Lecture) -> URL? {
        guard !item.file.isEmpty, !item.file.contains("/"), item.file.hasSuffix(".docx") else { return nil }
        let url = folder.appendingPathComponent(item.file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func export(_ source: Lecture) throws -> Lecture {
        var item = source
        let rows = try lines(item)
        guard !rows.isEmpty else { throw StoreError.empty }
        if !item.stopped { item.notices.append("Phiên bị gián đoạn. Chỉ khôi phục nội dung đã ghi.") }
        item.samples = max(item.samples, rows.last!.end)
        item.stopped = true
        if item.file.isEmpty {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
            let base = "Kinah_" + formatter.string(from: item.began)
            item.file = base + ".docx"
            if try document(item) != nil || list().contains(where: { $0.file == item.file && $0.id != item.id }) {
                item.file = base + "_" + item.id.prefix(8) + ".docx"
            }
        }
        guard item.file.hasSuffix(".docx"), !item.file.contains("/") else { throw StoreError.database }
        item.exported = false
        try save(item)
        let output = folder.appendingPathComponent(item.file)
        let data = try Word.make(item, rows)
        #if os(iOS)
        try data.write(to: output, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: output, options: .atomic)
        #endif
        guard try output.resourceValues(forKeys: [.fileSizeKey]).fileSize == data.count else { throw StoreError.database }
        item.exported = true
        try save(item)
        return item
    }
}
