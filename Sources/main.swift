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

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model: Monitor = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return Monitor(reader: DLPReader(url: microsoftStore),
                       store: StateStore(url: base.appendingPathComponent("DLPWatch/watch-v1.json")),
                       preferences: Preferences())
    }()
    private var item: NSStatusItem!
    private let menu = NSPopover()
    private var panel: NSPanel?
    private var dismissTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageLeading
        menu.delegate = self
        menu.behavior = .transient
        menu.animates = false
        model.redraw = { [weak self] in self?.render() }
        model.notify = { [weak self] count in self?.banner(count, test:false) }
        model.demo = { [weak self] in self?.banner(0,test:true) }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(wake),name:NSWorkspace.didWakeNotification,object:nil)
        render()
        model.start()
    }
    @objc func wake() { model.wake() }
    func render() {
        let n = model.state.unread
        let manual = model.interval == .manual
        let imageName = model.issue != nil ? "exclamationmark.triangle" :
            n > 0 ? "exclamationmark.shield.fill" : manual ? "pause.circle" : "checkmark.shield"
        item.button?.image = NSImage(systemSymbolName:imageName,accessibilityDescription:"DLP Watch")
        item.button?.title = n > 0 ? " \(n)" : ""
        let cadence = manual ? "Manual checks" : "Every \(model.interval.title)"
        item.button?.toolTip = model.issue ?? "DLP Watch · \(n) unread · \(cadence)"
    }
    @objc func toggle() {
        if menu.isShown { menu.performClose(nil); return }
        panel?.orderOut(nil)
        guard let button = item.button else {return}
        menu.contentViewController = NSHostingController(rootView:Dashboard(monitor:model))
        menu.contentSize = Dashboard.size
        NSApp.activate()
        menu.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
    }
    func popoverDidClose(_ notification: Notification) {
        // Release the list and any filter text until the next open.
        if !menu.isShown { menu.contentViewController = nil }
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
