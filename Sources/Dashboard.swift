import SwiftUI

struct Dashboard: View {
    static let size = NSSize(width: 384, height: 492)
    enum Tab: String { case unread, all, settings }

    @ObservedObject var monitor: Monitor
    @State private var tab: Tab = .unread
    @State private var filter = ""
    @State private var expandedKey: String?

    private var manual: Bool { monitor.interval == .manual }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                tabButton(.unread, "Unread", "tray.fill", count: monitor.state.unread)
                tabButton(.all, "All high", "square.stack.3d.up.fill", count: monitor.snapshot.findings.count)
                tabButton(.settings, "Settings", "gearshape.fill")
            }
            .padding(8)
            Divider()
            if tab == .settings {
                settings
            } else {
                findings
            }
            Divider()
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .onChange(of: tab) { _, _ in
            filter = ""
            expandedKey = nil
        }
    }

    private func tabButton(_ page: Tab, _ title: String, _ symbol: String, count: Int? = nil) -> some View {
        let active = tab == page
        return Button {
            tab = page
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 16)).frame(height: 18)
                HStack(spacing: 4) {
                    Text(title)
                    if let count {
                        Text(count, format: .number).monospacedDigit()
                    }
                }
                .font(.system(size: 12, weight: active ? .semibold : .medium))
                .lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 6)
            .foregroundStyle(active ? Color.white : Color.secondary)
            .background(active ? Color(red: 0.17, green: 0.39, blue: 0.86) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var status: String {
        if monitor.checking { return "Checking…" }
        if let date = monitor.lastCheck {
            let style: Date.FormatStyle.DateStyle = Calendar.current.isDateInToday(date) ? .omitted : .numeric
            return "Checked " + date.formatted(date: style, time: .standard)
        }
        return manual ? "Manual checks" : "Waiting for first check"
    }

    private var heading: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("DLP Watch").font(.system(size: 15, weight: .semibold))
                HStack(spacing: 5) {
                    Circle()
                        .fill(monitor.issue != nil ? Color.orange : manual || monitor.lastCheck == nil ? .secondary : .green)
                        .frame(width: 6, height: 6)
                    Text(status).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button(action: monitor.refresh) {
                Label("Check now", systemImage: "arrow.clockwise")
            }
            .controlSize(.small)
            .disabled(monitor.checking)
            .keyboardShortcut("r")
            .help("Check now (⌘R)")
        }
        .padding(.top, 12).padding(.bottom, 10)
    }

    private var sortOptions: some View {
        Picker("Sort by date", selection: $monitor.sort) {
            ForEach(FindingSort.allCases) { mode in
                Text(mode.title).tag(mode)
            }
        }
        .labelsHidden()
    }

    private var tools: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Filter files or detections", text: $filter)
                    .textFieldStyle(.plain)
                if !filter.isEmpty {
                    Button { filter = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).accessibilityLabel("Clear filter")
                }
            }
            .font(.system(size: 12))
            .padding(.horizontal, 8).frame(height: 26)
            .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 7))
            Menu {
                sortOptions.pickerStyle(.inline)
            } label: {
                Label(monitor.sort.byMarker ? "Marker date" : "Seen date",
                      systemImage: monitor.sort.newestFirst ? "arrow.down" : "arrow.up")
                    .labelStyle(.titleAndIcon)
            }
            .menuStyle(.button).buttonStyle(.borderless)
            .fixedSize()
            .help("Sort by date · " + monitor.sort.title)
            .accessibilityLabel("Sort by date, " + monitor.sort.title)
        }
        .padding(.bottom, 9)
    }

    private var findings: some View {
        let rows = monitor.findings(unreadOnly: tab == .unread, filter: filter)
        return VStack(spacing: 0) {
            heading
            if let issue = monitor.issue {
                Label(issue + (manual ? " Choose Check now to retry." : " Retrying automatically."),
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.callout).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 10)
            }
            if !rows.isEmpty || !filter.isEmpty {
                tools
                Divider()
            }
            if rows.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows, id: \.key) { hit in
                            FindingRow(hit: hit, record: monitor.state.active[hit.key],
                                       byMarker: monitor.sort.byMarker, expandedKey: $expandedKey)
                            if hit.key != rows.last?.key { Divider() }
                        }
                    }
                }
                .id(monitor.sort)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(.horizontal, 16)
    }

    private var emptyState: some View {
        VStack(spacing: 9) {
            if monitor.issue != nil {
                Image(systemName: "exclamationmark.triangle").font(.title).foregroundStyle(.orange)
                Text("Check unavailable").font(.headline)
            } else if monitor.lastCheck == nil {
                Image(systemName: manual ? "pause.circle" : "clock").font(.title)
                Text(manual && !monitor.checking ? "Automatic checks are off" : "Checking…").font(.headline)
                if manual && !monitor.checking {
                    Text("Choose Check now to load findings.")
                }
            } else if !filter.isEmpty {
                Image(systemName: "magnifyingglass").font(.title)
                Text("No matching findings").font(.headline)
                Button("Clear filter") { filter = "" }.buttonStyle(.link)
            } else {
                Image(systemName: "checkmark.shield").font(.title).foregroundStyle(.teal)
                Text(tab == .unread ? "No unread findings" : "No high-confidence findings").font(.headline)
                if tab == .unread && !monitor.snapshot.findings.isEmpty {
                    Button("View all high-confidence findings") { tab = .all }.buttonStyle(.link)
                } else {
                    Text("Findings with a score of 76–100 appear here.")
                }
            }
        }
        .imageScale(.large).font(.callout)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Monitoring", systemImage: "clock").font(.headline)
            HStack {
                Text("Refresh interval")
                Spacer()
                Picker("Refresh interval", selection: $monitor.interval) {
                    ForEach(RefreshInterval.allCases) { interval in
                        Text(interval.title).tag(interval)
                    }
                }
                .labelsHidden().frame(width: 156, alignment: .trailing)
            }
            Text(manual
                 ? "Choose Check now to refresh. Automatic checks on launch and wake are off."
                 : "Also checks on launch and wake. Longer intervals reduce load but can miss brief changes.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Label("Findings", systemImage: "calendar").font(.headline)
            HStack {
                Text("Sort by date")
                Spacer()
                sortOptions.frame(width: 156, alignment: .trailing)
            }
            Text("Marker is the time recorded by Microsoft. Seen is when DLP Watch noticed a change. Missing dates appear last.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Label("Alerts", systemImage: "bell").font(.headline)
            Text("Banners show only a count and disappear after eight seconds. File details stay in this menu.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Test banner") { monitor.demo?() }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if tab == .settings {
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                Text("DLP Watch " + (version ?? "")).foregroundStyle(.secondary)
                Spacer()
                Button("Quit DLP Watch") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
            } else {
                Button(action: monitor.acknowledge) {
                    Label("Mark all read", systemImage: "checkmark.circle")
                }
                .disabled(monitor.checking || monitor.state.unread == 0)
                .help("Mark all current findings read, including hidden results")
                Spacer()
                Button { tab = .settings } label: {
                    Label(manual ? "Manual" : "Every " + monitor.interval.title, systemImage: "clock")
                        .foregroundStyle(.secondary)
                }
                .help("Change refresh interval")
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12))
        .padding(.horizontal, 16).frame(height: 40)
    }
}

private struct FindingRow: View {
    let hit: Finding
    let record: WatchState.Record?
    let byMarker: Bool
    @Binding var expandedKey: String?
    @State private var hovered = false

    private var expanded: Bool { expandedKey == hit.key }
    private var unread: Bool { record?.unread == true }
    private var marker: Date? { FindingSort.markerDate(hit.markerTime) }

    private var timestamp: String {
        guard let date = byMarker ? marker : record?.detected else {
            return byMarker ? "No marker date" : "Initial scan"
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Button { expandedKey = expanded ? nil : hit.key } label: {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        if unread {
                            Circle().fill(.blue).frame(width: 7, height: 7).accessibilityLabel("Unread")
                        }
                        Text(verbatim: URL(fileURLWithPath: hit.path).lastPathComponent)
                            .font(.system(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Text(hit.confidence, format: .number)
                            .monospacedDigit().font(.system(size: 13, weight: .semibold))
                            .accessibilityLabel("Confidence \(hit.confidence) out of 100")
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).frame(width: 10)
                    }
                    GeometryReader { proxy in
                        Capsule().fill(.primary.opacity(0.08))
                            .overlay(alignment: .leading) {
                                Capsule().fill(unread ? Color.blue : Color.teal)
                                    .frame(width: proxy.size.width * CGFloat(hit.confidence) / 100)
                            }
                    }
                    .frame(height: 5)
                    .help("Confidence score · 76–100 qualifies as high")
                    HStack(spacing: 10) {
                        Text(verbatim: hit.label).lineLimit(expanded ? nil : 1)
                        Spacer(minLength: 0)
                        Text(timestamp).foregroundStyle(.secondary).fixedSize()
                    }
                    .font(.system(size: 11))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(expanded ? "Hide details" : "Show details")
            if expanded {
                VStack(alignment: .leading, spacing: 7) {
                    Text(verbatim: hit.path).font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                        GridRow {
                            Text("Confidence").foregroundStyle(.secondary)
                            Text("\(hit.confidence) of 100")
                        }
                        GridRow {
                            Text("Unique matches").foregroundStyle(.secondary)
                            Text(hit.count, format: .number)
                        }
                        GridRow {
                            Text("Marker").foregroundStyle(.secondary)
                            Text(marker?.formatted(date: .abbreviated, time: .standard) ?? "Unavailable")
                        }
                        GridRow {
                            Text("Seen").foregroundStyle(.secondary)
                            Text(record?.detected?.formatted(date: .abbreviated, time: .standard) ?? "No change recorded")
                        }
                    }
                }
                .font(.system(size: 11))
            }
        }
        .padding(.vertical, 11)
        .background((hovered || expanded ? Color.primary.opacity(0.045) : .clear)
            .clipShape(RoundedRectangle(cornerRadius: 8)).padding(.horizontal, -6))
        .onHover { hovered = $0 }
    }
}
