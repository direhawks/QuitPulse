import AppKit

@MainActor final class AutoClean: NSObject {
    private struct State: Codable {
        var active = false
        var rules = [CleanRule]()
        var history = [String]()
    }
    private var state = State()
    private var timer: Timer?
    private var worker: Task<Void,Never>?
    private var generation = 0
    private let prefs = UserDefaults.standard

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
        timer?.invalidate()
        guard worker == nil, state.active,
              let next = state.rules.filter({$0.enabled}).map(\.next).min() else { return }
        timer = Timer.scheduledTimer(withTimeInterval:max(0.5,next.timeIntervalSinceNow),repeats:false) { [weak self] _ in
            Task { @MainActor in self?.run() }
        }
        timer?.tolerance = 10
    }
    private func run(_ manual: String? = nil) {
        guard worker == nil, state.active,
              let rule = state.rules.first(where:{ r in r.enabled && (manual.map { $0 == r.path } ?? (r.next <= Date())) })
        else { schedule(); return }
        let token = generation
        worker = Task {
            let job = Task.detached(priority:.utility) { () -> (CleanRule,String) in
                var copy = rule
                do {
                    let result = try copy.scan(now:Date(),cancel:{ Task.isCancelled })
                    return (copy,result)
                } catch {
                    copy.seen.removeAll()
                    return (copy,"Skipped · "+error.localizedDescription)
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

    private enum Command {
        case master, add, history, toggle, remove, finder, now, hours(Int)
    }
    private final class Entry: NSMenuItem {
        var command: Command?
        var path = ""
    }
    private func add(_ menu:NSMenu,_ title:String,_ command:Command? = nil,_ path:String = "",_ checked:Bool = false) {
        let item = Entry(title:title,action:command == nil ? nil : #selector(choose(_:)),keyEquivalent:"")
        item.target = self
        item.command = command
        item.path = path
        item.state = checked ? .on : .off
        menu.addItem(item)
    }
    func menu() -> NSMenu {
        let menu = NSMenu()
        add(menu,"Enable AutoClean",.master,"",state.active)
        menu.addItem(.separator())
        add(menu,"Folders")
        for rule in state.rules where !rule.trash { append(rule,to:menu) }
        add(menu,"Add folder…",.add)
        menu.addItem(.separator())
        append(state.rules.first(where:{$0.trash}) ?? CleanRule(path:CleanRule.bin.path,identity:"",trash:true),to:menu)
        menu.addItem(.separator())
        add(menu,worker == nil ? "Cleanup history…" : "Cleaning… · History",.history)
        return menu
    }
    private func append(_ r:CleanRule,to menu:NSMenu) {
        let item = menu.addItem(withTitle:r.name+" · "+(r.enabled ? "\(r.hours) h" : "Off"),action:nil,keyEquivalent:"")
        let sub = NSMenu()
        item.submenu = sub
        add(sub,(r.path as NSString).abbreviatingWithTildeInPath)
        add(sub,"Enabled",.toggle,r.path,r.enabled)
        sub.addItem(.separator())
        add(sub,r.trash ? "Minimum time in Trash" : "Minimum file age")
        for h in CleanRule.choices { add(sub,h == 1 ? "Every hour" : "Every \(h) hours",.hours(h),r.path,h == r.hours) }
        sub.addItem(.separator())
        add(sub,"Last check · "+(r.last.map(stamp) ?? "Never"))
        add(sub,"Next · "+(state.active && r.enabled ? stamp(r.next) : "Paused"))
        sub.addItem(.separator())
        if !r.trash { add(sub,"Open in Finder",.finder,r.path) }
        add(sub,r.trash ? "Delete eligible files now…" : "Clean now…",state.active && r.enabled && worker == nil ? .now : nil,r.path)
        if !r.trash { add(sub,"Remove folder",.remove,r.path) }
    }
    @objc private func choose(_ item: Entry) {
        guard let command = item.command else { return }
        let path = item.path
        switch command {
        case .master: state.active.toggle()
        case .history:
            _ = alert("Cleanup history",state.history.isEmpty ? "No checks yet." : state.history.prefix(12).joined(separator:"\n"))
            return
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
                        id = try CleanRule.folderID(rule.url,trash:trash)
                        guard trash || id == rule.identity else { throw CleanRule.FolderIssue.changed }
                        if !trash, try CleanRule.validate(rule.url),
                           !alert("Enable cloud cleanup?","Removing files from this folder also removes them from synced devices. Only locally available files are eligible.\n"+path,"Enable") { return }
                    } catch {
                        _ = alert("Cannot enable "+rule.name,error.localizedDescription)
                        return
                    }
                    if trash {
                        guard alert("Enable permanent deletion?","All eligible regular files in your local Trash, including files moved by other apps, will be permanently deleted after at least \(rule.hours) h of observation. This cannot be undone.","Enable") else { return }
                        let hours = rule.hours
                        rule = CleanRule(path:path,identity:id,trash:true)
                        rule.hours = hours
                    }
                }
                rule.enabled.toggle()
                rule.seen.removeAll()
                rule.next = Date().addingTimeInterval(trash && rule.enabled ? 0 : rule.interval)
                if rule.enabled { state.active = true }
            case .hours(let hours):
                if trash && rule.enabled && hours < rule.hours {
                    guard alert("Shorten permanent deletion delay?","Files observed in Trash for \(hours) h may be permanently deleted.","Change") else { return }
                }
                rule.hours = hours
                rule.next = Date().addingTimeInterval(rule.interval)
            case .remove: state.rules.removeAll { $0.path == path }
            case .finder: NSWorkspace.shared.open(rule.url); return
            case .now:
                if alert(trash ? "Permanently delete eligible files?" : "Move eligible files to Trash?",path+"\nMinimum age · \(rule.hours) h","Continue") { run(path) }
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
