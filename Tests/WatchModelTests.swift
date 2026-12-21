import Foundation
import SQLite3

// Pump main-queue completions without waiting for a real polling interval.
private func finish(_ monitor: Monitor) throws {
    let deadline = Date().addingTimeInterval(5)
    while monitor.checking && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.005))
    }
    try check(!monitor.checking, "Monitor did not finish in time")
}

func testWatchModel() throws {
    let suite = "DLPWatch.ModelTests.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { throw TestFailure("Cannot create isolated defaults") }
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = Preferences(defaults: defaults)
    preferences.interval = .manual

    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(suite)
    try fm.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: dir) }
    let reader = DLPReader(url: dir.appendingPathComponent("fixture.db"))
    let store = StateStore(url: dir.appendingPathComponent("state.json"))
    var db: OpaquePointer?
    guard sqlite3_open(reader.url.path, &db) == SQLITE_OK else { throw TestFailure("Fixture open failed") }
    defer { sqlite3_close(db) }
    func sql(_ statement: String) throws {
        try check(sqlite3_exec(db, statement, nil, nil, nil) == SQLITE_OK, "Fixture update failed")
    }
    try sql("""
        CREATE TABLE xattr_name (xid INTEGER, name TEXT);
        INSERT INTO xattr_name VALUES (1,'com.microsoft.defender.dlp.marker#C');
        CREATE TABLE xattr_sysdata (dev INTEGER, ino INTEGER, time TEXT, path TEXT, value BLOB, xid INTEGER);
        INSERT INTO xattr_sysdata VALUES(1,1,'2025-03-01 09:00:00','/example/one.pdf',
            CAST('[{"C":1,"CL":90,"DI":"a","DN":"First","UC":1}]' AS BLOB),1);
        """)

    let monitor = Monitor(reader: reader, store: store, preferences: preferences)
    var alerts: [Int] = []
    monitor.notify = { alerts.append($0) }
    monitor.start()
    monitor.wake()
    try check(monitor.timer == nil && !monitor.checking, "Manual launch or wake started a check")
    try check(try store.load() == nil, "Manual launch created a baseline")
    monitor.refresh()
    try finish(monitor)
    try check(monitor.snapshot.findings.count == 1 && alerts.isEmpty, "Manual baseline should be quiet")

    monitor.interval = .minute
    try check(monitor.checking, "Re-enabling automatic checks did not refresh")
    try finish(monitor)
    guard let first = monitor.timer else { throw TestFailure("No automatic timer") }
    try check(first.timeInterval == 60, "Incorrect automatic interval")
    monitor.interval = .minutes15
    try check(!first.isValid && !monitor.checking, "Changing intervals kept the old timer or started an extra scan")
    guard let second = monitor.timer else { throw TestFailure("No replacement timer") }
    try check(second.timeInterval == 900 && preferences.interval == .minutes15, "Replacement interval was not saved")

    try sql("""
        INSERT INTO xattr_sysdata VALUES(1,2,'2025-03-02 09:00:00','/example/two.pdf',
            CAST('[{"C":1,"CL":88,"DI":"b","DN":"Second","UC":1},{"C":1,"CL":92,"DI":"c","DN":"Third","UC":1}]' AS BLOB),1);
        """)
    second.fire()
    monitor.refresh()
    try finish(monitor)
    try check(alerts == [2] && monitor.state.unread == 2, "Overlapping requests duplicated or missed alerts")
    try check(monitor.findings(unreadOnly: true, filter: "TWO").count == 2, "Unread path filter failed")
    try check(monitor.findings(unreadOnly: false, filter: "third").count == 1, "Detector filter failed")
    try check(monitor.findings(unreadOnly: false, filter: "").last?.label == "First", "Newest marker order failed")
    monitor.sort = .markerOldest
    try check(monitor.findings(unreadOnly: false, filter: "").first?.label == "First", "Changing order did not update the list")
    try check(preferences.sort == .markerOldest, "Sort preference was not saved")

    monitor.acknowledge()
    try finish(monitor)
    try check(monitor.findings(unreadOnly: true, filter: "").isEmpty, "Mark all read left unread findings")
    try check(try store.load()?.unread == 0, "Mark all read was not persisted")
    let previous = monitor.lastCheck
    try sql("DELETE FROM xattr_sysdata")
    monitor.wake()
    try check(!second.isValid && monitor.checking, "Wake did not renew the timer and refresh")
    try finish(monitor)
    try check(monitor.issue != nil && previous != nil && monitor.lastCheck == previous, "Failed scan advanced last check")
    try check(monitor.snapshot.findings.count == 3 && alerts == [2], "Failed scan lost the list or raised an alert")

    let wakeTimer = monitor.timer
    monitor.interval = .manual
    monitor.wake()
    try check(wakeTimer?.isValid == false && monitor.timer == nil && !monitor.checking, "Manual setting left checks active")
    let next = Monitor(reader: reader, store: store, preferences: preferences)
    next.start()
    try check(!next.checking && next.timer == nil && next.sort == .markerOldest, "Restart did not honor saved choices")
}
