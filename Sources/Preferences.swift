import Foundation

private struct MarkerParser {
    // SQLite records UTC without a zone. Also accept ISO 8601 timestamps with
    // explicit offsets. Require a whole, valid date so bad markers sort last.
    private let timestamp = #/
        (?<year>[0-9]{4})-(?<month>[0-9]{2})-(?<day>[0-9]{2})[\x20T]
        (?<hour>[0-9]{2}):(?<minute>[0-9]{2}):(?<second>[0-9]{2})
        (?<fraction>\.[0-9]{1,9})?
        (?:Z|(?<sign>[+-])(?<zoneHour>[0-9]{2}):?(?<zoneMinute>[0-9]{2}))?
    /#
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    func date(_ value: String) -> Date? {
        guard let parts = value.wholeMatch(of: timestamp)?.output else { return nil }
        let components = DateComponents(year: Int(parts.year), month: Int(parts.month), day: Int(parts.day),
                                        hour: Int(parts.hour), minute: Int(parts.minute), second: Int(parts.second))
        guard components.isValidDate(in: Self.utc), let date = Self.utc.date(from: components) else { return nil }
        let fraction = parts.fraction.flatMap { Double($0) } ?? 0
        let hours = parts.zoneHour.flatMap { Int($0) } ?? 0
        let minutes = parts.zoneMinute.flatMap { Int($0) } ?? 0
        guard hours < 24, minutes < 60 else { return nil }
        let offset = (parts.sign == "-" ? -1 : 1) * (hours * 3600 + minutes * 60)
        return date.addingTimeInterval(fraction - Double(offset))
    }
}

enum FindingSort: String, CaseIterable, Identifiable {
    case markerNewest, markerOldest, seenNewest, seenOldest

    var id: Self { self }
    var byMarker: Bool { self == .markerNewest || self == .markerOldest }
    var newestFirst: Bool { self == .markerNewest || self == .seenNewest }
    var title: String {
        (byMarker ? "Marker" : "Seen") + (newestFirst ? " · newest" : " · oldest")
    }

    static func markerDate(_ value: String) -> Date? {
        MarkerParser().date(value)
    }

    func sorted(_ findings: [Finding], state: WatchState) -> [Finding] {
        // Parse just once per finding, outside the comparison loop.
        let parser = MarkerParser()
        let dated = findings.map { finding in
            let marker = parser.date(finding.markerTime)
            let seen = state.active[finding.key]?.detected
            return (finding: finding, first: byMarker ? marker : seen, second: byMarker ? seen : marker)
        }
        func precedes(_ lhs: Date?, _ rhs: Date?) -> Bool {
            guard let lhs else { return false }
            guard let rhs else { return true }
            return newestFirst ? lhs > rhs : lhs < rhs
        }
        return dated.sorted { lhs, rhs in
            if lhs.first != rhs.first { return precedes(lhs.first, rhs.first) }
            if lhs.second != rhs.second { return precedes(lhs.second, rhs.second) }
            return lhs.finding.key < rhs.finding.key
        }.map(\.finding)
    }
}

enum RefreshInterval: Int, CaseIterable, Identifiable {
    case manual = 0, seconds30 = 30, minute = 60, minutes5 = 300
    case minutes15 = 900, minutes30 = 1800, hour = 3600

    var id: Self { self }
    var title: String {
        switch self {
        case .manual: return "Manual"
        case .seconds30: return "30 seconds"
        case .minute: return "1 minute"
        case .minutes5, .minutes15, .minutes30: return "\(rawValue / 60) minutes"
        case .hour: return "1 hour"
        }
    }
}

struct Preferences {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var sort: FindingSort {
        get { defaults.string(forKey: "findingSort").flatMap(FindingSort.init(rawValue:)) ?? .markerNewest }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "findingSort") }
    }

    var interval: RefreshInterval {
        get {
            // integer(forKey:) returns zero for missing keys, which would disable automatic checks.
            guard let number = defaults.object(forKey: "refreshIntervalSeconds") as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let seconds = number as? Int else { return .seconds30 }
            return RefreshInterval(rawValue: seconds) ?? .seconds30
        }
        nonmutating set { defaults.set(newValue.rawValue, forKey: "refreshIntervalSeconds") }
    }
}
