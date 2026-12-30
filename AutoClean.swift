import AppKit

@MainActor final class AutoClean: NSObject {
    struct State: Codable {
        var active = false
        var rules = [CleanRule]()
        var history = [String]()
        mutating func clearHistory() { history.removeAll() }
    }
    private(set) var state = State()
    var changed: (() -> Void)?
    private(set) var scanning = false
    private(set) var inventory: String?
    private(set) var candidates = [String:String]()
    var volumePaths: [String] {
        Set(candidates.keys).union((binRule.volumeBins ?? [:]).keys).sorted()
    }
    private var scanID = 0

    func clearInventory() {
        scanID += 1
        candidates.removeAll()
        inventory = nil
        changed?()
    }

    func scanTrash() {
        guard !scanning, worker == nil else { return }
        scanning = true
        candidates.removeAll()
        inventory = nil
        let token = scanID
        schedule()
        Task {
            let result = await Task.detached(priority:.utility) {
                let snapshot = TrashInventory.discover()
                return (snapshot.report(Self.finderItems()),snapshot.candidates)
            }.value
            if token == scanID { inventory = result.0; candidates = result.1 }
            scanning = false
            schedule()
        }
    }

    // One bulk query on explicit request. No user values enter the script.
    nonisolated private static func finderItems() -> String? {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath:"/usr/bin/osascript")
        task.arguments = ["-e","""
            with timeout of 20 seconds
                tell application id "com.apple.finder"
                    set itemCount to count of items of trash
                    if itemCount is 0 then return "0"
                    try
                        set locations to URL of every item of trash
                    on error
                        return itemCount as text
                    end try
                end tell
                set AppleScript's text item delimiters to linefeed
                return (itemCount as text) & linefeed & (locations as text)
            end timeout
            """]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }
        return String(data:data,encoding:.utf8)
    }

    var busy: Bool { worker != nil }
    var binRule: CleanRule { state.rules.first(where:{$0.trash}) ?? CleanRule(path:CleanRule.bin.path,identity:"",trash:true) }
    #if SNAPSHOT
    func sample() {
        state.active = true
        state.rules = [CleanRule(path:CleanRule.home.path+"/Library/Mobile Documents/com~apple~CloudDocs/Screendumps",identity:"demo",trash:false,enabled:true),
                       CleanRule(path:CleanRule.home.path+"/Downloads",identity:"demo2",trash:false,enabled:true,minuteOverride:30)]
    }
    #endif
    private var timer: Timer?
    private var worker: Task<Void,Never>?
    private var generation = 0
    private let prefs = UserDefaults.standard

    nonisolated static func denied(_ error: Error) -> Bool {
        let ns = error as NSError
        return (error as? CleanRule.FolderIssue) == .permission ||
            (ns.domain == NSCocoaErrorDomain && [257,513].contains(ns.code)) ||
            (ns.domain == NSPOSIXErrorDomain && [1,13].contains(ns.code))
    }

    nonisolated static func diagnostic(_ error: Error, trash: Bool) -> String {
        let ns = error as NSError
        let code = "\(ns.domain) \(ns.code)"
        if trash && denied(error) {
            return "Trash access denied. Use AutoClean → Trash → Check access…"
        }
        return error.localizedDescription+" ("+code+")"
    }

    func clearHistory() {
        guard !state.history.isEmpty else { return }
        state.clearHistory()
        save()
        changed?()
    }

    private func showTrashError(_ error: Error) {
        guard Self.denied(error) else {
            _ = alert("Cannot access Trash",error.localizedDescription)
            return
        }
        let message = """
        macOS blocked access to your local Trash. In Privacy & Security, allow only Trash if offered. Otherwise, Full Disk Access grants access to all files on your Mac. Enable it only if you trust this app.

        Check the currently running copy of QuitPulse, quit and reopen it, then use Check access again.

        \(Bundle.main.bundlePath)
        """
        if alert("Trash access denied",message,"Open Privacy Settings") {
            let settings = NSWorkspace.shared
            if !settings.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!) {
                settings.open(URL(string:"x-apple.systempreferences:com.apple.preference.security")!)
            }
        }
    }

    func checkTrashAccess() {
        do {
            _ = try CleanRule.checkTrashAccess()
            _ = alert("Trash is accessible","QuitPulse can read the local Trash. No files were deleted. The minimum age still applies.")
        } catch { showTrashError(error) }
    }

    func start() {
        if let data = prefs.data(forKey:"autoClean.v1"),
           let saved = try? JSONDecoder().decode(State.self,from:data) { state = saved }
        NSWorkspace.shared.notificationCenter.addObserver(self,selector:#selector(wake(_:)),name:NSWorkspace.didWakeNotification,object:nil)
        schedule()
    }
    @objc private func wake(_ note: Notification) { schedule() }

    private func save() {
        if let data = try? JSONEncoder().encode(state) { prefs.set(data,forKey:"autoClean.v1") }
    }
    private func schedule() {
        changed?()
        timer?.invalidate()
        guard !scanning, worker == nil, state.active,
              let next = state.rules.filter({$0.enabled}).map(\.next).min() else { return }
        timer = Timer.scheduledTimer(withTimeInterval:max(0.5,next.timeIntervalSinceNow),repeats:false) { [weak self] _ in
            Task { @MainActor in self?.run() }
        }
        timer?.tolerance = 10
    }
    private func run(_ manual: String? = nil) {
        guard !scanning, worker == nil, state.active,
              let rule = state.rules.first(where:{ r in r.enabled && (manual.map { $0 == r.path } ?? (r.next <= Date())) })
        else { schedule(); return }
        let token = generation
        defer { changed?() }
        worker = Task {
            let job = Task.detached(priority:.utility) { () -> (CleanRule,String) in
                var copy = rule
                do {
                    let result = try copy.scan(now:Date(),cancel:{ Task.isCancelled })
                    return (copy,result)
                } catch {
                    copy.seen.removeAll()
                    return (copy,"Skipped · "+AutoClean.diagnostic(error,trash:copy.trash))
                }
            }
            let (updated,summary) = await withTaskCancellationHandler(operation:{ await job.value },onCancel:{ job.cancel() })
            worker = nil
            if generation == token, let index = state.rules.firstIndex(where:{$0.path == rule.path}) {
                state.rules[index] = updated
                state.rules[index].last = Date()
                state.rules[index].next = Date().addingTimeInterval(rule.interval)
                state.history.insert(stamp(Date())+" · "+rule.name+" · "+summary,at:0)
                state.history = Array(state.history.prefix(50))
                save()
            }
            schedule()
        }
    }

    private func stamp(_ date: Date) -> String {
        DateFormatter.localizedString(from:date,dateStyle:.short,timeStyle:.short)
    }
    private func alert(_ title: String,_ detail: String,_ action: String? = nil) -> Bool {
        NSApp.activate(ignoringOtherApps:true)
        let dialog = NSAlert()
        dialog.messageText = title
        dialog.informativeText = detail
        dialog.addButton(withTitle:action == nil ? "OK" : "Cancel")
        if let action { dialog.addButton(withTitle:action) }
        return dialog.runModal() == .alertSecondButtonReturn
    }

    enum Command {
        case master, volumeTrash(String), cloudTrash, add, toggle, remove, finder, now, minutes(Int)
    }
    func choose(_ command:Command,_ path:String = "") {
        defer { changed?() }
        switch command {
        case .master: state.active.toggle()
        case .volumeTrash(let location):
            guard let index = state.rules.firstIndex(where:{$0.trash && $0.enabled}) else { return }
            var bins = state.rules[index].volumeBins ?? [:]
            if bins.removeValue(forKey:location) == nil {
                guard let id = candidates[location],
                      alert("Enable permanent deletion here?",location+"\nEligible files in this macOS Trash may be permanently deleted on the next check, including synced items if iCloud Trash is enabled. Minimum age · "+CleanRule.label(state.rules[index].minutes)+". This cannot be undone.","Enable") else { return }
                bins[location] = id
            }
            state.rules[index].volumeBins = bins
        case .cloudTrash:
            guard let index = state.rules.firstIndex(where:{$0.trash && $0.enabled}) else { return }
            let enable = state.rules[index].includeCloud != true
            if enable && !alert("Include iCloud Trash?","Eligible downloaded files in iCloud Trash may be permanently deleted across all synced devices on the next check. This cannot be undone.","Enable") { return }
            state.rules[index].includeCloud = enable
        case .add:
            NSApp.activate(ignoringOtherApps:true)
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.allowsMultipleSelection = true
            guard panel.runModal() == .OK else { return }
            for url in panel.urls {
                do {
                    let id = try CleanRule.folderID(url,trash:false)
                    guard !state.rules.contains(where:{$0.identity == id || $0.path == url.path}) else {
                        _ = alert("Folder already added",url.path)
                        continue
                    }
                    state.rules.append(CleanRule(path:url.path,identity:id,trash:false))
                } catch { _ = alert("Cannot add "+url.lastPathComponent,error.localizedDescription) }
            }
        default:
            let trash = path == CleanRule.bin.path
            var rule = state.rules.first(where:{$0.path == path}) ?? CleanRule(path:path,identity:"",trash:trash)
            switch command {
            case .toggle:
                if !rule.enabled {
                    let id: String
                    do {
                        id = try trash ? CleanRule.checkTrashAccess() : CleanRule.folderID(rule.url,trash:false)
                        guard trash || id == rule.identity else { throw CleanRule.FolderIssue.changed }
                        if !trash, try CleanRule.validate(rule.url),
                           !alert("Enable cloud cleanup?","Removing files from this folder also removes them from synced devices. Only locally available files are eligible.\n"+path,"Enable") { return }
                    } catch {
                        if trash { showTrashError(error) }
                        else { _ = alert("Cannot enable "+rule.name,Self.diagnostic(error,trash:false)) }
                        return
                    }
                    if trash {
                        guard alert("Enable permanent deletion?","All eligible regular files in your local Trash, including files moved by other apps, will be permanently deleted after at least \(CleanRule.label(rule.minutes)) in Trash. Older files may be deleted on the first check. This cannot be undone.","Enable") else { return }
                        let minutes = rule.minutes
                        rule = CleanRule(path:path,identity:id,trash:true)
                        rule.minutes = minutes
                    }
                }
                rule.enabled.toggle()
                rule.seen.removeAll()
                rule.next = Date().addingTimeInterval(trash && rule.enabled ? 0 : rule.interval)
                if rule.enabled { state.active = true }
            case .minutes(let minutes):
                guard CleanRule.choices.contains(minutes) else { return }
                if trash && rule.enabled && minutes < rule.minutes {
                    guard alert("Shorten permanent deletion delay?","Files in enabled Trash locations for \(CleanRule.label(minutes)) may be permanently deleted.","Change") else { return }
                }
                rule.minutes = minutes
                rule.next = Date().addingTimeInterval(rule.interval)
            case .remove: state.rules.removeAll { $0.path == path }
            case .finder: NSWorkspace.shared.open(rule.url); return
            case .now:
                if alert(trash ? "Permanently delete eligible files?" : "Move eligible files to Trash?",path+((rule.volumeBins ?? [:]).isEmpty ? "" : " and approved volume Trash locations")+(rule.includeCloud == true ? " and iCloud Trash" : "")+"\nMinimum age · \(CleanRule.label(rule.minutes))","Continue") { run(path) }
                return
            default: return
            }
            if case .remove = command {} else if let i = state.rules.firstIndex(where:{$0.path == path}) {
                state.rules[i] = rule
            } else { state.rules.append(rule) }
        }
        generation += 1
        worker?.cancel()
        save()
        schedule()
    }
}
