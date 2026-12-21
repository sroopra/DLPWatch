import Foundation
import SQLite3
import CryptoKit
import Darwin

// The only production input. Open it read-only, with live WAL visibility.
let microsoftStore = URL(fileURLWithPath: "/Library/Application Support/Microsoft/DLP/store/xattr_sysdata.db")
let markerName = "com.microsoft.defender.dlp.marker#C"

enum WatchError: String, Error {
    case unavailable = "Cannot read the local DLP database."
    case locked = "The DLP database is busy."
    case incompatible = "The DLP database format is unfamiliar."
    case incomplete = "Some markers could not be decoded. Keeping the last successful check."
    case stateRead = "The local watch history is unreadable."
    case stateWrite = "Could not save the private watch history."
    case noData = "No DLP markers available yet."
}

struct Finding {
    let key: String, path: String, label: String
    let confidence: Int, count: Int
    let markerTime: String
}

struct Snapshot {
    var findings: [Finding] = []
    var warningCount = 0
    var rows = 0
    var classified = 0
}

struct DLPReader {
    let url: URL

    // Markers have a binary envelope. Only the top-level classification array is used.
    // In particular, the nested CA histogram must never be treated as more findings.
    private static let start = Data("[{\"C\":".utf8)
    private static let tag = Data("\"DN\":".utf8)
    private static let confidenceTag = Data("\"CL\":".utf8)

    private static func number(_ value: Any?) -> Int? {
        if let n = value as? String { return Int(n) }
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() { return Int(n.stringValue) }
        return nil
    }

    private static func decode(_ data: Data, file: String, path: String, time: String) throws -> [Finding] {
        let dataStart = data.range(of: start)
        guard let dataStart else {
            if data.range(of: tag) != nil || data.range(of: confidenceTag) != nil { throw WatchError.incomplete }
            return []
        }
        let bytes = data[dataStart.lowerBound...]
        var depth = 0, quoted = false, escape = false
        var end: Data.Index?
        for i in bytes.indices {
            let b = bytes[i]
            if escape { escape = false; continue }
            if quoted && b == 92 { escape = true; continue }
            if b == 34 { quoted.toggle(); continue }
            if quoted { continue }
            if b == 91 { depth += 1 }
            if b == 93 {
                depth -= 1
                if depth == 0 { end = i; break }
            }
        }
        guard let end, bytes[(end + 1)...].range(of: tag) == nil,
              let values = try JSONSerialization.jsonObject(with: Data(bytes[...end])) as? [[String:Any]],
              !values.isEmpty else { throw WatchError.incomplete }
        var result: [Finding] = []
        for obj in values {
            guard let score = number(obj["CL"]), (0...100).contains(score),
                  let id = obj["DI"] as? String, !id.isEmpty,
                  let label = obj["DN"] as? String, !label.isEmpty,
                  let count = number(obj["UC"]), count >= 0 else { throw WatchError.incomplete }
            guard score > 75 else { continue }
            let key = Data(SHA256.hash(data: Data((file + ":" + id.lowercased()).utf8))).base64EncodedString()
            result.append(Finding(key: key, path: path, label: label, confidence: score, count: count, markerTime: time))
        }
        return result
    }

    func read() throws -> Snapshot {
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        defer { if let db = handle { sqlite3_close(db) } }
        guard status == SQLITE_OK, let db = handle, sqlite3_db_readonly(db,"main") == 1 else { throw WatchError.unavailable }
        sqlite3_busy_timeout(db, 1200)
        guard sqlite3_exec(db, "PRAGMA query_only=ON; PRAGMA trusted_schema=OFF; PRAGMA temp_store=MEMORY",nil,nil,nil) == SQLITE_OK else { throw WatchError.unavailable }
        var st: OpaquePointer?
        // Retrieve only the relevant BLOBs. No files at the recorded paths are opened.
        let query = """
        SELECT d.dev, d.ino, d.path, d.time,
          CASE WHEN instr(d.value,CAST('"DN":' AS BLOB)) > 0
                 OR instr(d.value,CAST('"CL":' AS BLOB)) > 0
                 OR instr(d.value,CAST('[{"C":' AS BLOB)) > 0 THEN d.value END
        FROM xattr_sysdata AS d JOIN xattr_name AS n ON n.xid=d.xid
        WHERE n.name='\(markerName)'
        """
        let prepared = sqlite3_prepare_v2(db,query,-1,&st,nil)
        defer { sqlite3_finalize(st) }
        if prepared == SQLITE_BUSY || prepared == SQLITE_LOCKED { throw WatchError.locked }
        guard prepared == SQLITE_OK, let st else { throw WatchError.incompatible }
        var result = Snapshot()
        var seen = Set<String>()
        while true {
            let rc = sqlite3_step(st)
            if rc == SQLITE_DONE { break }
            if rc == SQLITE_BUSY || rc == SQLITE_LOCKED { throw WatchError.locked }
            guard rc == SQLITE_ROW else { throw WatchError.unavailable }
            result.rows += 1
            guard let bytes = sqlite3_column_blob(st,4) else { continue }
            result.classified += 1
            let length = Int(sqlite3_column_bytes(st,4))
            guard let path = sqlite3_column_text(st,2), length > 0, length <= 16_777_216 else {
                result.warningCount += 1; continue
            }
            do {
                let key = "\(sqlite3_column_int64(st,0)):\(sqlite3_column_int64(st,1))"
                let stamp = sqlite3_column_text(st,3).map { String(cString: $0) } ?? ""
                let decoded = try Self.decode(Data(bytes: bytes, count: length), file: key,
                                               path: String(cString: path), time: stamp)
                for hit in decoded where seen.insert(hit.key).inserted { result.findings.append(hit) }
            } catch { result.warningCount += 1 }
        }
        return result
    }
}

struct WatchState: Codable, Equatable {
    struct Record: Codable, Equatable {
        var count: Int
        var unread: Bool
        var detected: Date?
    }
    var version = 1
    var active: [String:Record] = [:]
    var unread: Int { active.values.filter { $0.unread }.count }
}

struct Update {
    let state: WatchState
    let newCount: Int
    let baseline: Bool
}

struct StateStore {
    let url: URL

    func load() throws -> WatchState? {
        do {
            let state = try JSONDecoder().decode(WatchState.self, from: Data(contentsOf: url))
            guard state.version == 1 else { throw WatchError.stateRead }
            return state
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
        catch { throw WatchError.stateRead }
    }

    func save(_ state: WatchState) throws {
        do {
            let fm = FileManager.default
            let dir = url.deletingLastPathComponent()
            try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard (try fm.attributesOfItem(atPath: dir.path)[.type] as? FileAttributeType) == .typeDirectory else { throw WatchError.stateWrite }
            try JSONEncoder().encode(state).write(to: url, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        } catch { throw WatchError.stateWrite }
    }

    func process(_ snapshot: Snapshot, previous: WatchState?, now: Date) throws -> Update {
        guard snapshot.warningCount == 0 else { throw WatchError.incomplete }
        guard snapshot.rows > 0 else { throw WatchError.noData }
        if let previous, !previous.active.isEmpty && snapshot.classified == 0 { throw WatchError.incomplete }
        var state = WatchState()
        var newCount = 0
        for hit in snapshot.findings {
            let old = previous?.active[hit.key]
            let fresh = previous != nil && (old == nil || hit.count > (old?.count ?? 0))
            if fresh { newCount += 1 }
            state.active[hit.key] = .init(count: hit.count, unread: fresh || (old?.unread == true),
                                          detected: fresh ? now : old?.detected)
        }
        if state != previous { try save(state) }
        return Update(state: state, newCount: newCount, baseline: previous == nil)
    }
}
