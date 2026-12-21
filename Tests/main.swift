import Foundation
import SQLite3

private struct TestFailure: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}

private func check(_ condition: Bool, _ message: String) throws {
    if !condition { throw TestFailure(message) }
}

private func expectFailure(_ message: String, _ operation: () throws -> Void) throws {
    do { try operation() } catch { return }
    throw TestFailure(message)
}

private func runTests() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent("DLPWatch-\(UUID().uuidString)")
    try fm.createDirectory(at: dir, withIntermediateDirectories: false,
                           attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: dir) }
    let dbURL = dir.appendingPathComponent("synthetic.db")
    let stateURL = dir.appendingPathComponent("private-state.json")
    let reader = DLPReader(url: dbURL)
    let store = StateStore(url: stateURL)
    try expectFailure("Missing database must throw") { _ = try reader.read() }
    try check(!fm.fileExists(atPath: dbURL.path), "Reader created a database")

    var handle: OpaquePointer?
    let result = sqlite3_open(dbURL.path, &handle)
    defer { sqlite3_close(handle) }
    guard result == SQLITE_OK, let db = handle else { throw TestFailure("Fixture open failed") }
    func sql(_ statement: String) throws {
        guard sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK else {
            throw TestFailure(String(cString: sqlite3_errmsg(db)))
        }
    }
    // Keep the writer open so updates are visible only through the WAL.
    try sql("""
        PRAGMA journal_mode=WAL;
        PRAGMA wal_autocheckpoint=0;
        CREATE TABLE xattr_name (xid INTEGER, name TEXT);
        INSERT INTO xattr_name VALUES (1,'com.microsoft.defender.dlp.marker#C');
        """)
    try expectFailure("Incomplete schema must throw") { _ = try reader.read() }
    try sql("CREATE TABLE xattr_sysdata (dev INTEGER, ino INTEGER PRIMARY KEY, time TEXT, path TEXT, value BLOB, xid INTEGER)")

    func put(_ inode: Int, _ confidence: String, count: Int = 1, truncated: Bool = false) throws {
        var json = """
        [{"C":"\(count)","CA":[{"C":"\(count)","CL":"\(confidence)","UC":"\(count)"}],"CL":"\(confidence)","DI":"fixture-id","DN":"Test name","PV":"1","RC":"0","UC":"\(count)"}]
        """
        if truncated { json.removeLast() }
        let hex = ([0x00, 0xff, 0x02] + Array(json.utf8) + [0x00, 0xfe])
            .map { String(format: "%02x", $0) }.joined()
        try sql("""
            INSERT OR REPLACE INTO xattr_sysdata VALUES
            (7,\(inode),strftime('%Y-%m-%d %H:%M:%f','now'),'/Users/example/sample-\(inode).pdf',X'\(hex)',1)
            """)
    }

    try put(1, "85")
    try put(2, "75")
    var state = try store.load()
    try check(state == nil, "Fresh installation should have no state")
    let initial = try reader.read()
    try check(initial.warningCount == 0 && initial.findings.count == 1, "75 must not qualify")
    guard let first = initial.findings.first else { throw TestFailure("Missing example") }
    try check(first.path == "/Users/example/sample-1.pdf" && first.label == "Test name"
              && first.count == 1 && first.confidence == 85 && !first.key.isEmpty, "Wrong decoded fields")

    func scan(_ expected: Int, _ reason: String, baseline: Bool = false) throws {
        let snapshot = try reader.read()
        let diff = try store.process(snapshot, previous: state, now: Date())
        try check(diff.newCount == expected && diff.baseline == baseline, reason)
        state = diff.state
    }
    try scan(0, "First scan must be silent", baseline: true)
    try scan(0, "Repeated scan alerted")
    try put(3, "95")
    try check(fm.fileExists(atPath: dbURL.path + "-wal"), "Expected WAL fixture")
    try scan(1, "New high-confidence match missed")
    try put(2, "76")
    try scan(1, "75 to 76 must alert")
    try put(3, "95", count: 2)
    try scan(1, "Increased unique count missed")
    try sql("UPDATE xattr_sysdata SET path='/Users/example/renamed.pdf' WHERE ino=1")
    try scan(0, "Rename should preserve identity")
    state = try StateStore(url: stateURL).load()
    try scan(0, "Restart replayed earlier findings")
    try check(state?.unread == 2, "Restart lost unread status or counted a change twice")

    let before = try Data(contentsOf: stateURL)
    let persisted = String(decoding: before, as: UTF8.self)
    for field in ["/Users/example", "renamed.pdf", "sample-", "fixture-id", "Test name"] {
        try check(!persisted.contains(field), "Saved state contains a raw filename or detector")
    }
    let attributes = try fm.attributesOfItem(atPath: stateURL.path)
    try check((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600, "Expected private state file")
    for truncated in [false, true] {
        try put(4, truncated ? "85" : "bad", truncated: truncated)
        let suspect = try reader.read()
        try check(suspect.warningCount > 0, "Malformed marker passed silently")
        try expectFailure("Malformed scan advanced state") {
            _ = try store.process(suspect, previous: state, now: Date())
        }
        try check(try Data(contentsOf: stateURL) == before, "Malformed scan changed persisted state")
    }
    try put(4, "85")
    try scan(1, "Recovery missed the repaired marker")
    try scan(0, "Recovery duplicated an alert")
    try put(4, "74")
    try scan(0, "Dropping below the threshold triggered an alert")
    try check(state?.unread == 2, "Resolved match should leave the current list")
    try put(4, "99")
    try scan(1, "A recurring match should alert again")
    try sql("DELETE FROM xattr_sysdata")
    try expectFailure("Empty store must preserve the previous check") {
        _ = try store.process(reader.read(), previous: state, now: Date())
    }
    let lastGood = try store.load()
    try check(lastGood == state, "Empty store cleared the last successful state")
}

do {
    try runTests()
    print("PASS: synthetic DLP reader and notification state tests")
} catch {
    fputs("FAIL: \(error)\n", stderr)
    exit(1)
}
