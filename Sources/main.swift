import AppKit
import SwiftUI
import Darwin

// CLI verification emits counts only. No UI, state file, or notification.
if CommandLine.arguments.dropFirst().first == "--check" {
    do {
        let scan = try DLPReader(url: microsoftStore).read()
        let paths = Set(scan.findings.map(\.path)).count
        print("Markers: \(scan.rows)   High: \(scan.findings.count)   Paths: \(paths)   Decode errors: \(scan.warningCount)")
        exit(scan.warningCount == 0 && scan.rows > 0 ? 0 : 1)
    } catch { fputs("Unable to read the DLP store.\n", stderr); exit(1) }
}

final class Monitor: ObservableObject {
    @Published var showAll = false
    @Published var expandedKey: String?
    @Published var filterText = ""
    @Published var snapshot = Snapshot()
    @Published var state = WatchState()
    @Published var lastCheck: Date?
    @Published var issue: String?
    @Published var checking = false
    var redraw: (() -> Void)?
    var notify: ((Int) -> Void)?
    var demo: (() -> Void)?
    private let worker = DispatchQueue(label: "local.dlpwatch.read", qos: .utility)
    private let store: StateStore
    private let reader = DLPReader(url: microsoftStore)
    private var timer: Timer?

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        store = StateStore(url: base.appendingPathComponent("DLPWatch/watch-v1.json"))
    }
    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 2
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
        guard !checking else { return }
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

struct Row: View {
    let hit: Finding
    let record: WatchState.Record?
    @ObservedObject var monitor: Monitor
    private var expanded: Bool { monitor.expandedKey == hit.key }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top,spacing: 8) {
                Image(systemName: record?.unread == true ? "circle.fill" : "doc.text")
                    .font(.system(size: 12)).foregroundStyle(record?.unread == true ? Color.orange : Color.secondary)
                    .padding(.top, 2)
                VStack(alignment: .leading,spacing: 4) {
                    Text(URL(fileURLWithPath: hit.path).lastPathComponent)
                        .font(.system(size: 13, weight: .semibold)).lineLimit(expanded ? nil : 1).truncationMode(.middle)
                    Text(hit.label).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false,vertical: true)
                    if let seen = record?.detected {
                        Text("Seen " + seen.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 4)
                Text("\(hit.confidence)").monospacedDigit().font(.system(size: 12,weight: .bold))
                    .foregroundStyle(.orange).padding(.vertical,3).padding(.horizontal,7).background(.orange.opacity(0.13), in: Capsule())
                    .help("Confidence level, not a probability")
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(.tertiary).padding(.top,4)
            }.contentShape(Rectangle()).onTapGesture { monitor.expandedKey = expanded ? nil : hit.key }
            if expanded {
                VStack(alignment:.leading,spacing:5) {
                    Text(hit.path).font(.system(size:11,design:.monospaced)).textSelection(.enabled).fixedSize(horizontal:false, vertical:true)
                    Text("Unique matches: \(hit.count)").font(.caption)
                    if !hit.markerTime.isEmpty { Text("Marker time (UTC)  " + String(hit.markerTime.prefix(19))).font(.caption) }
                }
                .foregroundStyle(.secondary).padding(.leading,20)
            }
        }.padding(.vertical,10)
    }
}

struct Dashboard: View {
    @ObservedObject var monitor: Monitor
    private var all: Bool { monitor.showAll }
    private var search: String { monitor.filterText }
    var matches: [Finding] {
        let s = monitor.state.active
        return monitor.snapshot.findings.filter { f in
            (all || s[f.key]?.unread == true) && (search.isEmpty || f.path.localizedCaseInsensitiveContains(search) || f.label.localizedCaseInsensitiveContains(search))
        }.sorted { l,r in
            let a = s[l.key]?.detected ?? .distantPast, b = s[r.key]?.detected ?? .distantPast
            if a != b { return a > b }
            if l.markerTime != r.markerTime { return l.markerTime > r.markerTime }
            return l.key < r.key
        }
    }
    var body: some View {
        let rows = matches
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing:10) {
                Image(systemName:"checkmark.shield.fill").font(.system(size:28)).foregroundStyle(.teal)
                VStack(alignment:.leading, spacing:3) {
                    Text("DLP Watch").font(.headline)
                    Text(monitor.lastCheck.map { "Last checked " + $0.formatted(date:.omitted,time:.standard) } ?? "Waiting for first check")
                        .foregroundStyle(.secondary).font(.caption)
                }
                Spacer()
                Button { monitor.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Check now").disabled(monitor.checking)
            }.padding(.bottom,14)
            if let issue = monitor.issue {
                Label(issue + " Retrying automatically.",systemImage:"exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.callout).fixedSize(horizontal:false,vertical:true).padding(.bottom,10)
            }
            Picker("View",selection:$monitor.showAll) {
                Text("Unread (\(monitor.state.unread))").tag(false)
                Text("All high (\(monitor.snapshot.findings.count))").tag(true)
            }.labelsHidden().pickerStyle(.segmented).padding(.bottom,10)
            if all || monitor.state.unread > 0 {
                TextField("Filter by filename or detection", text:$monitor.filterText).textFieldStyle(.roundedBorder).padding(.bottom,10)
            }
            Divider()
            if rows.isEmpty {
                VStack(spacing:9) {
                    Image(systemName:monitor.issue == nil ? "shield" : "exclamationmark.triangle").font(.system(size:33)).foregroundStyle(.secondary)
                    Text(monitor.issue != nil ? "Check unavailable" : monitor.lastCheck == nil ? "Checking…" : !search.isEmpty ? "No results" : all ? "No current high matches" : "No unread findings")
                        .font(.headline)
                    Text(monitor.issue != nil ? "See the status above." : "New high-confidence file detections appear here.")
                        .font(.callout).foregroundStyle(.secondary)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:0) {
                        ForEach(rows,id:\.key) { f in
                            Row(hit:f,record:monitor.state.active[f.key],monitor:monitor)
                            Divider()
                        }
                    }.padding(.trailing,6)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            Divider()
            HStack {
                Text("High confidence · 76–100").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Mark all read") { monitor.acknowledge() }.disabled(monitor.checking || monitor.state.unread == 0)
                    .help("Mark all current findings read, including hidden results")
            }.padding(.vertical,10)
            Divider()
            HStack {
                Button("Test banner") { monitor.demo?() }
                Spacer()
                Text("Checks every 30 s").font(.caption).foregroundStyle(.secondary)
                Button("Quit") { NSApplication.shared.terminate(nil) }
            }.padding(.top,10)
        }
        .onChange(of:all) { _,_ in monitor.filterText = ""; monitor.expandedKey = nil }
        .padding(16).frame(width:412,height:464)
    }
}

// A short app-owned banner. No persistent Notification Center history, app permissions,
// sounds, filenames, matches or paths. The menu bar retains the unread count.
struct PrivateBanner: View {
    let count: Int
    let test: Bool
    let dismiss: () -> Void
    var body: some View {
        HStack(spacing:12) {
            Image(systemName:test ? "checkmark.shield.fill":"exclamationmark.shield.fill")
                .font(.system(size:27)).foregroundStyle(test ? Color.teal : Color.orange)
            VStack(alignment:.leading,spacing:4) {
                Text(test ? "DLP Watch · Test banner" : "DLP Watch").font(.headline)
                Text(test ? "Alerts are working. No new detection." : "\(count) new high-confidence " + (count == 1 ? "finding" : "findings"))
                    .font(.callout)
            }
            Spacer(minLength:0)
            Button(action:dismiss) { Image(systemName:"xmark.circle.fill").font(.title3).foregroundStyle(.secondary) }
                .buttonStyle(.plain).help("Dismiss")
        }.padding(.horizontal,16).frame(width:346,height:78)
            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:18,style:.continuous))
            .overlay(RoundedRectangle(cornerRadius:18).strokeBorder(.primary.opacity(0.12)))
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = Monitor()
    private var item: NSStatusItem!
    private let menu = NSPopover()
    private var panel: NSPanel?
    private var dismissTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageLeading
        menu.behavior = .transient
        menu.animates = false
        model.redraw = { [weak self] in self?.render() }
        model.notify = { [weak self] count in self?.banner(count, test:false) }
        model.demo = { [weak self] in self?.banner(0,test:true) }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(wake),name:NSWorkspace.didWakeNotification,object:nil)
        render()
        model.start()
    }
    @objc func wake() { model.refresh() }
    func render() {
        let n = model.state.unread
        let imageName = model.issue != nil ? "exclamationmark.triangle" : n > 0 ? "exclamationmark.shield.fill" : "checkmark.shield"
        item.button?.image = NSImage(systemSymbolName:imageName,accessibilityDescription:"DLP Watch")
        item.button?.title = n > 0 ? " \(n)" : ""
        item.button?.toolTip = model.issue ?? "DLP Watch · \(n) unread"
    }
    @objc func toggle() {
        if menu.isShown { menu.performClose(nil); return }
        panel?.orderOut(nil)
        guard let button = item.button else {return}
        model.showAll = false
        model.filterText = ""
        model.expandedKey = nil
        menu.contentViewController = NSHostingController(rootView:Dashboard(monitor:model))
        menu.contentSize = NSSize(width:412,height:464)
        NSApp.activate()
        menu.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !menu.isShown { toggle() }
        return true
    }
    func banner(_ n:Int,test:Bool) {
        guard let screen = item.button?.window?.screen ?? NSScreen.main else { return }
        dismissTimer?.invalidate()
        panel?.orderOut(nil)
        if test && menu.isShown { menu.performClose(nil) }
        let f = screen.visibleFrame
        let b = NSPanel(contentRect: NSRect(x:f.maxX-362,y:f.maxY-92,width:346,height:78),
                        styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        b.level = .floating
        b.isOpaque = false
        b.hasShadow = true
        b.backgroundColor = .clear
        b.hidesOnDeactivate = false
        b.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.transient,.ignoresCycle]
        b.contentView = NSHostingView(rootView:PrivateBanner(count:n,test:test,dismiss:{[weak self] in self?.panel?.orderOut(nil)}))
        panel = b
        b.orderFrontRegardless()
        dismissTimer = Timer.scheduledTimer(withTimeInterval:8,repeats:false) { [weak self] _ in self?.panel?.orderOut(nil) }
    }
}
umask(0o077)
let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
