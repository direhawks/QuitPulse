import SwiftUI
import AppKit
import ServiceManagement

@MainActor struct PulsePanel: View {
    @ObservedObject var app: Pulse
    private var clean: AutoClean { app.cleaner }
    private let mint = Color(red:0.38,green:0.91,blue:0.75)
    private let tabs = ["Overview","Apps","AutoClean","History","Settings"]
    private var paused: Bool { app.prefs.bool(forKey:"paused") }
    private var activeApps: Int { app.rules.keys.filter { !app.disabled.contains($0) }.count }
    private var blocked: Bool { !app.trusted || app.failure }
    private var status: String {
        if !app.trusted { return "Access needed" }
        if app.failure { return "Failed" }
        if paused { return "Paused" }
        return activeApps == 0 ? "Off" : "On"
    }
    private var updateLabel: String {
        if app.checking { return "Checking…" }
        return app.available.map { "Update to "+$0.version } ?? "Check for updates…"
    }
    private var version: String { Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0.2.7" }

    var body: some View {
        VStack(spacing:14) {
            HStack(spacing:10) {
                Image(nsImage:Self.logo).resizable().frame(width:36,height:36)
                Text("QuitPulse").font(.system(size:21,weight:.bold))
                Spacer()
                if app.available != nil { Button(updateLabel) { app.check() }.disabled(app.checking) }
                Button { app.tab = 4 } label: { Image(systemName:"gearshape").font(.title3) }.buttonStyle(.plain).help("Settings")
            }
            HStack(spacing:0) {
                ForEach(tabs.indices,id:\.self) { i in
                    if i > 0 { Spacer() }
                    Button { app.tab = i } label: {
                        Text(tabs[i]).font(.system(size:14,weight:.medium))
                            .foregroundStyle(app.tab == i ? mint : Color.secondary)
                            .padding(.bottom,9)
                            .overlay(alignment:.bottom) { if app.tab == i { Rectangle().fill(mint).frame(height:2) } }
                    }.buttonStyle(.plain)
                }
            }.overlay(alignment:.bottom) { Divider() }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:9) {
                    switch app.tab {
                    case 1: apps
                    case 2: cleanup
                    case 3: history
                    case 4: settings
                    default: overview
                    }
                }.padding(.horizontal,2).padding(.bottom,4)
            }.id(app.tab)
            Divider()
            HStack {
                Text("QuitPulse "+version)
                Spacer()
                Text("Apps · "+status).foregroundStyle(blocked ? Color.red : status == "On" ? mint : Color.secondary)
                Spacer()
                Circle().fill(clean.state.active ? mint : Color.secondary).frame(width:7,height:7)
                Text(clean.busy ? "Cleaning…" : clean.state.active ? "AutoClean on" : "AutoClean off")
                Spacer()
                Button("Quit") { app.stop() }.buttonStyle(.plain).keyboardShortcut("q")
            }.font(.caption).foregroundStyle(.secondary)
        }.padding(20).frame(width:490,height:475)
            .background(Color(red:0.09,green:0.10,blue:0.14))
            .tint(mint).environment(\.colorScheme,.dark)
    }
    private static let logo = NSImage(size:NSSize(width:64,height:64),flipped:false) { rect in
        drawQ(rect,template:false)
        return true
    }
    private func title(_ text:String) -> some View {
        Text(text.uppercased()).font(.system(size:11,weight:.semibold)).tracking(1.2).foregroundStyle(.secondary)
    }
    private func card<C: View>(@ViewBuilder _ content:()->C) -> some View {
        HStack(spacing:10) { content() }.padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:11))
    }
    private func symbol(_ name:String,_ color:Color) -> some View {
        Image(systemName:name).font(.system(size:20)).frame(width:26).foregroundStyle(color)
    }
    private func control(_ label:String,_ value:Bool,_ action:@escaping ()->Void) -> some View {
        Toggle(label,isOn:Binding(get:{value},set:{ if $0 != value { action() } }))
            .labelsHidden().toggleStyle(.switch).controlSize(.small).accessibilityLabel(Text(label))
    }

    @ViewBuilder private var overview: some View {
        title("Status")
        card {
            symbol("square.grid.2x2",mint)
            Text("Apps").bold()
            Spacer()
            Text(status == "On" ? "\(activeApps) enabled" : status).foregroundStyle(blocked ? Color.red : Color.secondary)
            Button("Manage") { app.tab = 1 }
        }
        card {
            symbol("folder",.cyan)
            Text("AutoClean").bold()
            Spacer()
            Text(clean.state.active ? "\(clean.state.rules.filter{$0.enabled}.count) enabled" : "Off").foregroundStyle(.secondary)
            Button("Manage") { app.tab = 2 }
        }
        permissions
        title("Latest cleanup")
        Text(clean.state.history.first ?? "No checks yet").foregroundStyle(.secondary)
    }
    @ViewBuilder private var permissions: some View {
        if !app.trusted {
            Label("Apps cannot quit automatically without Accessibility access.",systemImage:"exclamationmark.triangle.fill")
                .foregroundStyle(Color.red).font(.callout.bold())
            HStack {
                Button("Allow Accessibility…") { app.access() }
                Button("Show running app in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
            }
            Text("Already enabled? Remove the old QuitPulse entry in Accessibility and add the copy shown in Finder.").font(.caption).foregroundStyle(.secondary)
        }
        if app.failure { Text("App monitoring failed").foregroundStyle(Color.red); Button("Retry app monitoring") { app.refresh() } }
    }
    @ViewBuilder private var apps: some View {
        HStack {
            Text("Quit after last window closes").bold()
            Spacer()
            Button(paused ? "Resume" : "Pause") { app.pause() }
            Button("＋ Add app…") { app.add() }
        }
        permissions
        ForEach(app.rules.keys.sorted(),id:\.self) { id in
            let name = NSWorkspace.shared.urlForApplication(withBundleIdentifier:id)?.deletingPathExtension().lastPathComponent ?? id
            card {
                symbol("app",.purple)
                Text(name).lineLimit(1).help(id)
                Spacer()
                Picker("Delay",selection:Binding(get:{app.rules[id] ?? 1},set:{app.edit(id,delay:$0)})) {
                    ForEach(0...30,id:\.self) { n in Text(n == 0 ? "Immediate" : "\(n) s").tag(n) }
                }.labelsHidden().frame(width:108)
                control(name,!app.disabled.contains(id)) { app.toggle(id) }
                Button { app.edit(id,delay:nil) } label: { Image(systemName:"minus.circle") }.buttonStyle(.plain).help("Remove app rule")
            }
        }
    }
    @ViewBuilder private var cleanup: some View {
        HStack {
            Text("AutoClean").font(.headline)
            Spacer()
            control("AutoClean",clean.state.active) { clean.choose(.master) }
        }
        HStack {
            title("Folders")
            Spacer()
            Button("＋ Add folder…") { clean.choose(.add) }
        }
        if clean.state.rules.allSatisfy({$0.trash}) { Text("Add a folder to move older files to Trash.").foregroundStyle(.secondary) }
        ForEach(clean.state.rules.filter { !$0.trash },id:\.path) { rule in folder(rule) }
        HStack {
            title("Trash")
            Spacer()
            Button(clean.scanning ? "Scanning…" : "Scan Trash") { clean.scanTrash() }
                .disabled(clean.scanning || clean.busy)
                .help("Read-only comparison with Finder. May request Automation access.")
            Button("Check access…") { clean.checkTrashAccess() }
                .help("Check local Trash access without deleting files")
        }.padding(.top,5)
        if let result = clean.inventory {
            VStack(alignment:.leading,spacing:6) {
                Text("Read-only scan · no files deleted").bold()
                Text(verbatim:result).font(.caption).fixedSize(horizontal:false,vertical:true)
                Button("Dismiss") { clean.clearInventory() }
            }
        }
        folder(clean.binRule)
        if clean.binRule.enabled {
            HStack {
                Text("Include iCloud Trash")
                Spacer()
                control("Include iCloud Trash",clean.binRule.includeCloud == true) { clean.choose(.cloudTrash) }
            }
        }
        if clean.binRule.enabled {
            Text("Use Scan Trash to add a detected Trash location.").font(.caption).foregroundStyle(.secondary)
            ForEach(clean.volumePaths,id:\.self) { path in
                HStack {
                    VStack(alignment:.leading) {
                        Text("Volume Trash").bold()
                        Text(verbatim:path).font(.caption).fixedSize(horizontal:false,vertical:true)
                        if let saved = clean.binRule.volumeBins?[path], clean.inventory != nil, clean.candidates[path] != saved {
                            Text("Unavailable or changed. Disable and rescan.").foregroundStyle(.orange).font(.caption)
                        }
                    }
                    Spacer()
                    control("Volume Trash "+path,clean.binRule.volumeBins?[path] != nil) { clean.choose(.volumeTrash(path)) }
                }
            }
        }
        Text("Trash uses time since added, or first seen if unavailable. Recent changes restart the delay.").font(.caption).foregroundStyle(.secondary)
    }
    private func source(_ r:CleanRule) -> String {
        if r.trash { return "Permanent deletion" }
        let prefix = CleanRule.home.path+"/Library/"
        if r.path.hasPrefix(prefix+"Mobile Documents/") { return "iCloud Drive" }
        if r.path.hasPrefix(prefix+"CloudStorage/") { return String(r.path.dropFirst(prefix.count+13).prefix(while:{$0 != "/"})) }
        return (r.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }
    private func folder(_ r:CleanRule) -> some View {
        card {
            symbol(r.trash ? "trash" : "folder",r.trash ? .orange : .cyan)
            VStack(alignment:.leading,spacing:3) {
                Text(r.name).bold().lineLimit(1).truncationMode(.middle)
                Text(source(r)).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }.help(r.path)
            Spacer()
            Picker("Minimum age",selection:Binding(get:{r.minutes},set:{clean.choose(.minutes($0),r.path)})) {
                ForEach(CleanRule.choices,id:\.self) { n in Text(CleanRule.label(n)).tag(n) }
            }.labelsHidden().frame(width:88)
            control(r.name,r.enabled) { clean.choose(.toggle,r.path) }
            Menu {
                Text("Last check · "+(r.last.map { $0.formatted() } ?? "Never"))
                Text("Next · "+(clean.state.active && r.enabled ? r.next.formatted() : "Paused"))
                Divider()
                if !r.trash { Button("Open in Finder") { clean.choose(.finder,r.path) } }
                Button(r.trash ? "Delete eligible files now…" : "Clean now…") { clean.choose(.now,r.path) }
                    .disabled(!clean.state.active || !r.enabled || clean.busy)
                if !r.trash { Button("Remove folder rule") { clean.choose(.remove,r.path) } }
            } label: { Image(systemName:"ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width:22)
        }
    }
    @ViewBuilder private var history: some View {
        HStack {
            title("Cleanup history")
            Spacer()
            Button("Clear") { clean.clearHistory() }
                .disabled(clean.state.history.isEmpty)
                .help("Clear history only. Files and cleanup rules are unchanged.")
        }
        if clean.state.history.isEmpty { Text("No checks yet").foregroundStyle(.secondary) }
        ForEach(Array(clean.state.history.enumerated()),id:\.offset) { entry in
            card { Text(entry.element).fixedSize(horizontal:false,vertical:true) }
        }
    }
    @ViewBuilder private var settings: some View {
        title("General")
        card {
            Text("Launch at login")
            Spacer()
            control("Launch at login",SMAppService.mainApp.status == .enabled) { app.login() }
        }
        card {
            Text("Menu bar icon")
            Spacer()
            Button("Hide icon…") { app.hideIcon() }
        }
        permissions
        title("Updates")
        card {
            Text("QuitPulse "+version)
            Spacer()
            Button(updateLabel) { app.check() }.disabled(app.checking)
        }
    }
}
