import Combine
import Foundation

// UI and scheduling run on the main thread. The worker serializes all reads
// and state updates, including "Mark all read".
final class Monitor: ObservableObject {
    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var state = WatchState()
    @Published private(set) var lastCheck: Date?
    @Published private(set) var issue: String?
    @Published private(set) var checking = false

    @Published var sort: FindingSort {
        didSet {
            preferences.sort = sort
            ordered = nil
        }
    }
    @Published var interval: RefreshInterval {
        didSet {
            guard oldValue != interval else { return }
            preferences.interval = interval
            schedule()
            if oldValue == .manual { refresh() }
            redraw?()
        }
    }

    var redraw: (() -> Void)?
    var notify: ((Int) -> Void)?
    var demo: (() -> Void)?
    private let worker = DispatchQueue(label: "local.dlpwatch.read", qos: .utility)
    private let store: StateStore
    private let reader: DLPReader
    private let preferences: Preferences
    private var ordered: [Finding]?
    private(set) var timer: Timer?

    init(reader: DLPReader, store: StateStore, preferences: Preferences) {
        self.reader = reader
        self.store = store
        self.preferences = preferences
        sort = preferences.sort
        interval = preferences.interval
    }

    deinit { timer?.invalidate() }

    // Only sort when a list is actually displayed. Typing in the filter,
    // expanding a row and marking everything read don't change date order.
    func findings(unreadOnly: Bool, filter: String) -> [Finding] {
        let items = ordered ?? sort.sorted(snapshot.findings, state: state)
        ordered = items
        let search = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard unreadOnly || !search.isEmpty else { return items }
        return items.filter { hit in
            (!unreadOnly || state.active[hit.key]?.unread == true) &&
            (search.isEmpty || hit.path.localizedCaseInsensitiveContains(search) ||
             hit.label.localizedCaseInsensitiveContains(search))
        }
    }

    func start() {
        schedule()
        if interval != .manual { refresh() }
    }

    func wake() {
        guard interval != .manual else { return }
        // Replace a timer that may also be due immediately after sleep.
        schedule()
        refresh()
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard interval != .manual else { return }
        let seconds = TimeInterval(interval.rawValue)
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        timer?.tolerance = min(30, seconds * 0.1)
    }

    func refresh() {
        guard !checking else { return }
        checking = true
        worker.async { [self] in
            do {
                let prior = try store.load()
                let result = try reader.read()
                let now = Date()
                let update = try store.process(result, previous: prior, now: now)
                DispatchQueue.main.async { [self] in
                    ordered = nil
                    state = update.state
                    snapshot = result
                    lastCheck = now
                    issue = nil
                    checking = false
                    redraw?()
                    if update.newCount > 0 { notify?(update.newCount) }
                }
            } catch { showProblem(error) }
        }
    }

    func acknowledge() {
        guard !checking, state.unread > 0 else { return }
        checking = true
        var next = state
        for key in Array(next.active.keys) { next.active[key]?.unread = false }
        let final = next
        worker.async { [self] in
            do {
                try store.save(final)
                DispatchQueue.main.async { [self] in state = final; checking = false; redraw?() }
            } catch { showProblem(error) }
        }
    }

    private func showProblem(_ error: Error) {
        let message = (error as? WatchError)?.rawValue ?? "Could not check the DLP store."
        DispatchQueue.main.async { [self] in
            issue = message
            checking = false
            redraw?()
        }
    }
}
