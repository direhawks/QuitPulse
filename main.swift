import UniformTypeIdentifiers
import AppKit
import SwiftUI
import ServiceManagement

@MainActor
final class Pulse: NSObject, NSApplicationDelegate, NSPopoverDelegate, ObservableObject {
    let cleaner = AutoClean()
    let prefs = UserDefaults.standard
    let item = NSStatusBar.system.statusItem(withLength: 18)
    private let pop = NSPopover()
    @Published var tab = UserDefaults.standard.integer(forKey:"panelTab") {
        didSet { prefs.set(tab,forKey:"panelTab") }
    }
    var disabled = Set(UserDefaults.standard.stringArray(forKey:"disabledApps") ?? [])
    private var outsideMonitor: Any?
    private var localMonitor: Any?
    private func stopMonitoring() {
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        if let localMonitor { NSEvent.removeMonitor(localMonitor) }
        outsideMonitor = nil
        localMonitor = nil
    }
    private func dismissPanel() {
        guard pop.isShown, NSApp.modalWindow == nil,
              pop.contentViewController?.view.window?.attachedSheet == nil else { return }
        pop.close()
    }
    func applicationDidResignActive(_ notification:Notification) { dismissPanel() }
    func applicationWillTerminate(_ notification:Notification) { retry?.invalidate(); stopMonitoring() }
    private func watchClicks() {
        stopMonitoring()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown,.rightMouseDown,.otherMouseDown]
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching:clicks) { [weak self] _ in
            self?.dismissPanel()
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching:clicks) { [weak self] event in
            guard let self, let panel = self.pop.contentViewController?.view.window,
                  let target = event.window, target !== self.item.button?.window,
                  target.level.rawValue < NSWindow.Level.popUpMenu.rawValue else { return event }
            var window: NSWindow? = target
            while let current = window {
                if current === panel { return event }
                window = current.parent
            }
            self.dismissPanel()
            return event
        }
    }
    @objc func showPanel() {
        if pop.isShown { pop.performClose(nil); return }
        guard let button = item.button else { return }
        checkAccess()
        if !(0...4).contains(tab) { tab = 0 }
        pop.contentViewController = NSHostingController(rootView:PulsePanel(app:self))
        pop.animates = false
        pop.behavior = .transient
        pop.delegate = self
        NSApp.activate(ignoringOtherApps:true)
        pop.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        if pop.isShown { watchClicks() }
    }
    func popoverDidClose(_ notification:Notification) { stopMonitoring(); pop.contentViewController = nil }
    func notify() {
        if pop.isShown { objectWillChange.send() }
    }
    var checking = false
    var available: Release?
    var daily: Timer?
    private var retry: Timer?
    #if SNAPSHOT
    private(set) var trusted = true
    #else
    private(set) var trusted = false
    #endif
    private var misses = 0
    static func delay(granted: Bool, misses: Int) -> TimeInterval {
        granted ? 60 : (misses < 15 ? 2 : 30)
    }
    static func selection(_ rules:[String:Int], disabled:Set<String>, granted:Bool, paused:Bool) -> [String:Int] {
        granted && !paused ? rules.filter { !disabled.contains($0.key) } : [:]
    }
    private func scheduleAccessCheck() {
        retry?.invalidate()
        let interval = Self.delay(granted:trusted,misses:misses)
        retry = Timer.scheduledTimer(withTimeInterval:interval,repeats:false) { [weak self] _ in
            Task { @MainActor in self?.checkAccess() }
        }
        retry?.tolerance = interval / 5
    }
    private func checkAccess() {
        let granted = AXIsProcessTrusted()
        if granted != trusted { apply(granted:granted); return }
        if !granted { misses = min(15,misses+1) }
        scheduleAccessCheck()
    }
    func applicationDidBecomeActive(_ notification:Notification) { checkAccess() }
    var failure = false
    var rules: [String:Int] = [:]
    func configureStatusItem() {
        item.button?.toolTip = "QuitPulse"
        item.button?.imageScaling = .scaleNone
        item.button?.image = NSImage(size:NSSize(width:18,height:18),flipped:false) { rect in
            drawQ(rect,template:true)
            return true
        }
        item.button?.image?.isTemplate = true
    }
    func applicationDidFinishLaunching(_ note:Notification) {
        rules = prefs.dictionary(forKey:"rules") as? [String:Int] ?? ["com.apple.Preview":1]
        item.button?.target = self
        item.button?.action = #selector(showPanel)
        cleaner.changed = { [weak self] in self?.notify() }
        configureStatusItem()
        cleaner.start()
        checkSilently()
        daily = Timer.scheduledTimer(withTimeInterval:86400,repeats:true) { [weak self] _ in
            Task { @MainActor in self?.checkSilently() }
        }
        daily?.tolerance = 1800
        apply()
        item.isVisible = failure || !trusted || !prefs.bool(forKey:"hidden")
    }
    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool {
        prefs.set(false,forKey:"hidden")
        item.isVisible = true
        apply()
        return true
    }
    func apply(granted:Bool = AXIsProcessTrusted()) {
        trusted = granted
        misses = 0
        let selected = Self.selection(rules,disabled:disabled,granted:trusted,paused:prefs.bool(forKey:"paused"))
        let bytes = try? JSONEncoder().encode(selected)
        let json = bytes.flatMap {String(data:$0,encoding:.utf8)} ?? "{}"
        failure = !json.withCString { qp_apply($0) }
        if failure || !trusted { item.isVisible = true }
        scheduleAccessCheck()
        notify()
    }
    @objc func refresh() { apply() }
    func checkSilently() {
        guard !checking else { return }
        Task {
            if let release = try? await Release.latest(GitHub()), release.newer(than:Release.current) {
                available = release
                notify()
            }
        }
    }
    @objc func check() {
        guard !checking else { return }
        checking = true
        notify()
        Task {
            defer { checking = false; notify() }
            do {
                let latest = try await Release.latest(GitHub())
                let alert = NSAlert()
                NSApp.activate(ignoringOtherApps:true)
                guard latest.newer(than:Release.current) else {
                    available = nil
                    alert.messageText = "QuitPulse " + Release.current + " is up to date."
                    alert.runModal()
                    return
                }
                available = latest
                alert.messageText = "Update QuitPulse to " + latest.version + "?"
                alert.informativeText = "QuitPulse will verify the download and restart. macOS may ask you to grant Accessibility access again."
                alert.addButton(withTitle:"Update")
                alert.addButton(withTitle:"Later")
                guard alert.runModal() == .alertFirstButtonReturn else { return }
                try await latest.applyUpdate(to:Bundle.main.bundleURL)
                NSApp.terminate(nil)
            } catch { NSAlert(error:error).runModal() }
        }
    }
    @objc func access() {
        if AXIsProcessTrusted() { apply(granted:true); return }
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        apply()
    }
    @objc func stop() { NSApp.terminate(nil) }
    @objc func pause() { prefs.set(!prefs.bool(forKey:"paused"),forKey:"paused"); apply() }
    func edit(_ id:String,delay:Int?) {
        rules[id] = delay
        if delay == nil { disabled.remove(id) }
        save()
    }
    func toggle(_ id:String) {
        if !disabled.insert(id).inserted { disabled.remove(id) }
        save()
    }
    func save() {
        prefs.set(Array(disabled),forKey:"disabledApps")
        prefs.set(rules,forKey:"rules")
        apply()
    }
    @objc func add() {
        NSApp.activate(ignoringOtherApps:true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath:"/Applications")
        if panel.runModal() == .OK, let url = panel.url, let id = Bundle(url:url)?.bundleIdentifier,
           id != Bundle.main.bundleIdentifier, rules[id] == nil {
            rules[id] = 1
            save()
        }
    }
    @objc func login() {
        defer { notify() }
        do {
            let service = SMAppService.mainApp
            if service.status == .enabled { try service.unregister() }
            else if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            else { try service.register() }
        } catch { NSAlert(error:error).runModal() }
    }
    @objc func hideIcon() {
        let alert = NSAlert()
        alert.messageText = "Open QuitPulse again from Finder to restore the icon."
        alert.addButton(withTitle:"Hide")
        alert.addButton(withTitle:"Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            prefs.set(true,forKey:"hidden")
            pop.close()
            item.isVisible = false
        }
    }
}

MainActor.assumeIsolated {
    if CommandLine.arguments.contains("--smoke-test") {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let pulse = Pulse()
        pulse.configureStatusItem()
        let demo = ["A":10,"B":30]
        let accessOK = Pulse.selection(demo,disabled:[],granted:false,paused:false).isEmpty &&
            Pulse.selection(demo,disabled:["B"],granted:true,paused:false) == ["A":10] &&
            Pulse.selection(demo,disabled:[],granted:true,paused:true).isEmpty &&
            Pulse.delay(granted:false,misses:0) < Pulse.delay(granted:false,misses:15)
        let geometryOK = accessOK && pulse.item.length == 18 && pulse.item.button?.image?.size == NSSize(width:18,height:18) && pulse.item.button?.imageScaling == .scaleNone
        NSStatusBar.system.removeStatusItem(pulse.item)
        exit(Bundle.main.bundleIdentifier == "io.github.direhawks.QuitPulse" && Release.valid(Release.current) && geometryOK ? 0 : 1)
    }
    let app = NSApplication.shared
    let delegate = Pulse()
    #if SNAPSHOT
    snapshot(delegate)
    #endif
    app.setActivationPolicy(.accessory)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
