import UniformTypeIdentifiers
import AppKit
import ServiceManagement

@MainActor
final class Pulse: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let cleaner = AutoClean()
    let prefs = UserDefaults.standard
    let item = NSStatusBar.system.statusItem(withLength: 18)
    let menu = NSMenu()
    var checking = false
    var available: Release?
    var daily: Timer?
    var retry: Timer?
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
        menu.delegate = self
        item.menu = menu
        configureStatusItem()
        cleaner.start()
        checkSilently()
        daily = Timer.scheduledTimer(withTimeInterval:86400,repeats:true) { [weak self] _ in
            Task { @MainActor in self?.checkSilently() }
        }
        daily?.tolerance = 1800
        if !AXIsProcessTrusted() {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key:true] as CFDictionary)
        }
        apply()
        item.isVisible = failure || !AXIsProcessTrusted() || !prefs.bool(forKey:"hidden")
    }
    func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool) -> Bool {
        prefs.set(false,forKey:"hidden")
        item.isVisible = true
        apply()
        return true
    }
    func apply() {
        retry?.invalidate()
        let trusted = AXIsProcessTrusted()
        let active = trusted && !prefs.bool(forKey:"paused")
        let bytes = try? JSONEncoder().encode(active ? rules : [:])
        let json = bytes.flatMap {String(data:$0,encoding:.utf8)} ?? "{}"
        failure = !json.withCString { qp_apply($0) }
        if failure { item.isVisible = true }
        if !trusted {
            retry = Timer.scheduledTimer(withTimeInterval:4,repeats:false) { [weak self] _ in
                Task { @MainActor in self?.apply() }
            }
        }
    }
    @discardableResult
    func row(_ title:String,_ action:Selector?,_ parent:NSMenu? = nil,_ on:Bool = false) -> NSMenuItem {
        let r = NSMenuItem(title:title,action:action,keyEquivalent:"")
        r.target = self
        r.state = on ? .on : .off
        (parent ?? menu).addItem(r)
        return r
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        if failure { row("Retry",#selector(refresh)) }
        if !AXIsProcessTrusted() { row("Allow Accessibility…",#selector(access)) }
        row("Pause",#selector(pause),nil,prefs.bool(forKey:"paused"))
        menu.addItem(.separator())
        for id in rules.keys.sorted() {
            let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier:id)?.deletingPathExtension().lastPathComponent ?? id
            let sub = NSMenu()
            let entry = row(name+"  ·  "+String(rules[id]!)+" s",nil)
            entry.submenu = sub
            for n in 0...30 {
                let r = row(n == 0 ? "Immediately" : String(n)+" s",#selector(change(_:)),sub,rules[id] == n)
                r.representedObject = id
                r.tag = n
            }
            sub.addItem(.separator())
            let remove = row("Remove",#selector(change(_:)),sub)
            remove.tag = -1
            remove.representedObject = id
        }
        row("Add app…",#selector(add))
        menu.addItem(.separator())
        row("AutoClean",nil).submenu = cleaner.menu()
        menu.addItem(.separator())
        row("Launch at login",#selector(login),nil,SMAppService.mainApp.status == .enabled)
        row("Hide icon…",#selector(hideIcon))
        row(checking ? "Checking for updates…" : available.map { "Update to " + $0.version + "…" } ?? "Check for updates…", checking ? nil : #selector(check))
        row("Quit QuitPulse",#selector(stop)).keyEquivalent = "q"
    }
    @objc func refresh() { apply() }
    func checkSilently() {
        guard !checking else { return }
        Task {
            if let release = try? await Release.latest(GitHub()), release.newer(than:Release.current) {
                available = release
            }
        }
    }
    @objc func check() {
        guard !checking else { return }
        checking = true
        Task {
            defer { checking = false }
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
        NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        apply()
    }
    @objc func stop() { NSApp.terminate(nil) }
    @objc func pause() { prefs.set(!prefs.bool(forKey:"paused"),forKey:"paused"); apply() }
    @objc func change(_ sender:NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        rules[id] = sender.tag < 0 ? nil : sender.tag
        save()
    }
    func save() { prefs.set(rules,forKey:"rules"); apply() }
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
        let geometryOK = pulse.item.length == 18 && pulse.item.button?.image?.size == NSSize(width:18,height:18) && pulse.item.button?.imageScaling == .scaleNone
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
