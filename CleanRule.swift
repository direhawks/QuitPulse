import Foundation
import Darwin

struct CleanRule: Codable {
    static let choices = [15,30,60,360,720,1440]
    static func label(_ minutes:Int) -> String { minutes < 60 ? "\(minutes) min" : "\(minutes/60) h" }
    static let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
    #if CLEAN_TEST
    static let bin = home.appendingPathComponent(".quitpulse-test-"+UUID().uuidString)
    static let cloudBin = home.appendingPathComponent(".quitpulse-cloud-test-"+UUID().uuidString)
    #else
    static let cloudBin = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/.Trash",isDirectory:true)
    static let bin = home.appendingPathComponent(".Trash")
    #endif
    let path: String
    private(set) var identity: String
    let trash: Bool
    var enabled = false
    // Legacy rules store whole hours. Decode them without resetting other fields.
    private(set) var hours = 24
    var minuteOverride: Int?
    var minutes: Int {
        get { minuteOverride ?? hours*60 }
        set {
            guard Self.choices.contains(newValue) else { return }
            minuteOverride = newValue < 60 ? newValue : nil
            hours = newValue < 60 ? 24 : newValue/60
        }
    }
    var last: Date?
    var next = Date().addingTimeInterval(86400)
    var includeCloud: Bool?
    // Only explicit approvals survive a scan. Finder results never authorize deletion.
    var volumeBins: [String:String]?
    var cloudIdentity: String?
    var seen = [String:Date]()
    var url: URL { URL(fileURLWithPath:path) }
    var name: String { trash ? "Trash" : url.lastPathComponent }
    var interval: TimeInterval { Double(minutes)*60 }

    enum FolderIssue: String, LocalizedError {
        case outside = "Select a subfolder inside your home directory."
        case protectedPath = "System, hidden and application folders are protected."
        case library = "Only iCloud Drive and supported CloudStorage subfolders are allowed in Library."
        case root = "Choose a subfolder, not the entire cloud drive."
        case link = "Choose the original folder instead of a symbolic link."
        case owner = "This folder belongs to a different user."
        case changed = "The folder was replaced. Remove the rule and add the folder again."
        case permission = "Access denied. Check QuitPulse under System Settings → Privacy & Security → Files and Folders."
        var errorDescription: String? { rawValue }
    }

    static func cloudPath(_ parts: [String]) throws -> Bool {
        guard !parts.isEmpty else { throw FolderIssue.outside }
        guard !parts.contains(where:{ $0.hasPrefix(".") || ["app","bundle","framework","photoslibrary","sparsebundle","pkg"].contains(($0 as NSString).pathExtension.lowercased()) }),
              parts[0].lowercased() != "applications" else { throw FolderIssue.protectedPath }
        guard parts[0].lowercased() == "library" else { return false }
        guard parts.count >= 3 else { throw FolderIssue.library }
        let provider = parts[2]
        let supported = ["Dropbox","OneDrive","GoogleDrive"].contains { provider == $0 || provider.hasPrefix($0+"-") || provider.hasPrefix($0+" (") }
        guard parts[0] == "Library",
              (parts[1] == "Mobile Documents" && provider == "com~apple~CloudDocs") ||
              (parts[1] == "CloudStorage" && supported) else { throw FolderIssue.library }
        guard parts.count > 3 else { throw FolderIssue.root }
        return true
    }

    static func validate(_ folder: URL) throws -> Bool {
        let root = home.pathComponents
        let parts = folder.standardizedFileURL.pathComponents
        guard folder.isFileURL, parts.starts(with:root) else { throw FolderIssue.outside }
        let cloud = try cloudPath(Array(parts.dropFirst(root.count)))
        guard folder.resolvingSymlinksInPath().path == folder.standardizedFileURL.path else { throw FolderIssue.link }
        return cloud
    }

    static func allowed(_ folder: URL) -> Bool { (try? validate(folder)) != nil }

    static func folderID(_ folder: URL, trash: Bool) throws -> String {
        if trash {
            guard folder.path == bin.path || folder.path == cloudBin.path else { throw FolderIssue.protectedPath }
            if folder.path == cloudBin.path {
                guard folder.resolvingSymlinksInPath().path == folder.path else { throw FolderIssue.link }
            }
        } else { _ = try validate(folder) }
        return try directoryID(folder,trash:trash)
    }

    private static func directoryID(_ folder: URL, trash: Bool) throws -> String {
        var s = stat()
        guard lstat(folder.path,&s) == 0 else { throw lookupError() }
        guard (s.st_mode & S_IFMT) == S_IFDIR else { throw FolderIssue.changed }
        guard s.st_uid == getuid() else { throw FolderIssue.owner }
        if !trash && access(folder.path,R_OK | X_OK) != 0 { throw lookupError() }
        return "\(s.st_dev):\(s.st_ino):\(s.st_birthtimespec.tv_sec)"
    }

    // Exercise directory access, not just metadata. Never open a file or modify Trash.
    static func checkTrashAccess() throws -> String {
        let id = try folderID(bin,trash:true)
        let fd = open(bin.path,O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw lookupError() }
        guard let directory = fdopendir(fd) else {
            let error = lookupError()
            close(fd)
            throw error
        }
        defer { closedir(directory) }
        errno = 0
        if readdir(directory) == nil && errno != 0 { throw lookupError() }
        guard try folderID(bin,trash:true) == id else { throw FolderIssue.changed }
        return id
    }

    #if CLEAN_TEST
    static let testVolumeBin = home.appendingPathComponent(".quitpulse-volume-test-"+UUID().uuidString)
    #endif

    // Resolve only system Trash directories, once per pass, never per file.
    static func volumeRoots() -> [URL] {
        #if CLEAN_TEST
        return [testVolumeBin]
        #else
        let fm = FileManager.default
        let volumes = fm.mountedVolumeURLs(includingResourceValuesForKeys:[.volumeIsLocalKey],options:.skipHiddenVolumes) ?? []
        var paths: Set<String> = [bin.path,cloudBin.path]
        var roots = [URL]()
        for volume in volumes + [home,TrashInventory.drive] {
            guard (try? volume.resourceValues(forKeys:[.volumeIsLocalKey]).volumeIsLocal) == true,
                  let root = try? fm.url(for:.trashDirectory,in:.userDomainMask,appropriateFor:volume,create:false),
                  root.path != volume.path, root.path != home.path,
                  paths.insert(root.standardizedFileURL.path).inserted else { continue }
            roots.append(root.standardizedFileURL)
        }
        return roots
        #endif
    }

    static func volumeID(_ folder: URL) throws -> String {
        guard folder.resolvingSymlinksInPath().path == folder.standardizedFileURL.path else { throw FolderIssue.link }
        return try directoryID(folder,trash:true)
    }

    static func lookupError() -> Error {
        let code = errno
        if code == EACCES || code == EPERM { return FolderIssue.permission }
        return NSError(domain:NSPOSIXErrorDomain,code:Int(code))
    }

    // SF_DATALESS in XNU sys/stat.h. Check before querying any provider metadata.
    static func materialized(_ flags: UInt32) -> Bool { flags & 0x40000000 == 0 }

    static func available(_ ubiquitous: Bool?, _ status: URLUbiquitousItemDownloadingStatus?, iCloud: Bool) -> Bool {
        if iCloud || ubiquitous == true || status != nil { return status == .current }
        return true
    }

    static func eligible(minutes: Int, now: Date, changed: Date, arrival: Date) -> Bool {
        choices.contains(minutes) && now.timeIntervalSince(max(changed,arrival)) >= Double(minutes)*60
    }

    static func trashArrival(added: Date?, birth: Date, previous: Date?, now: Date, reset: Bool) -> Date {
        if reset { return now }
        if let added, added.timeIntervalSince1970 > 0, added >= birth, added <= now { return max(previous ?? added,added) }
        return previous ?? now
    }

    private struct Report {
        var found = 0, completed = 0, failed = 0, waiting = 0, offline = 0
        var bytes: Int64 = 0
        var notes = [String]()
        var firstFailure: String?
        func summary(_ trash: Bool) -> String {
            let skipped = found - completed - waiting - failed
            let size = bytes == 0 ? "0 KB" : "≈"+ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
            let action = trash ? "\(completed) deleted · \(size) freed" : "\(completed) moved to Trash"
            var fields = ["\(found) found",action,"\(skipped) skipped","\(waiting) waiting"]
            if offline > 0 { fields.append("\(offline) offline or unverified") }
            if let error = firstFailure { fields.append("\(failed) failed · "+error) }
            return (fields+notes).joined(separator:" · ")
        }
    }

    mutating func scan(now: Date, cancel: () -> Bool, move: (URL) throws -> Void = { try FileManager.default.trashItem(at:$0,resultingItemURL:nil) }) throws -> String {
        guard !trash || path == Self.bin.path else { throw FolderIssue.protectedPath }
        let verified = try Self.folderID(url,trash:trash)
        let reset = identity != verified
        guard !reset || trash else { throw FolderIssue.changed }
        var report = Report()
        var observed = [String:Date]()
        if reset { report.notes.append("Trash recreated · age tracking restarted") }
        try inspect(url,id:verified,cloud:false,reset:reset,now:now,report:&report,observed:&observed,cancel:cancel,move:move)
        identity = verified
        if trash && !cancel() {
            do {
                let cloudID = try Self.folderID(Self.cloudBin,trash:true)
                if cloudID != verified {
                    let before = report.found
                    try inspect(Self.cloudBin,id:cloudID,cloud:true,reset:cloudIdentity != nil && cloudIdentity != cloudID,now:now,report:&report,observed:&observed,cancel:cancel,move:move)
                    cloudIdentity = cloudID
                    report.notes.append("iCloud: \(report.found-before) found"+(includeCloud == true ? "" : " (read only)"))
                }
            } catch is CancellationError { throw CancellationError() }
            catch {
                let ns = error as NSError
                report.notes.append(ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOENT) ? "iCloud Trash not exposed" : "iCloud Trash unavailable · "+error.localizedDescription)
            }
        }
        if trash, let approvals = volumeBins, !approvals.isEmpty {
            var processed: Set<String> = [verified]
            if let cloudIdentity { processed.insert(cloudIdentity) }
            var accepted = 0
            for root in Self.volumeRoots() {
                if cancel() { throw CancellationError() }
                guard let expected = approvals[root.path],
                      let actual = try? Self.volumeID(root), actual == expected,
                      processed.insert(actual).inserted else { continue }
                let before = report.found
                do {
                    try inspect(root,id:actual,cloud:false,reset:false,now:now,report:&report,observed:&observed,cancel:cancel,move:move,volume:true)
                    accepted += 1
                    report.notes.append("Volume: \(report.found-before) found")
                } catch is CancellationError { throw CancellationError() }
                catch { report.notes.append("Volume scan failed") }
            }
            if accepted < approvals.count { report.notes.append("Volume unavailable or changed · Scan Trash to review") }
        }
        seen = observed
        return report.summary(trash)
    }

    private func inspect(_ folder: URL, id: String, cloud: Bool, reset: Bool, now: Date,
                         report: inout Report, observed: inout [String:Date],
                         cancel: () -> Bool, move: (URL) throws -> Void, volume: Bool = false) throws {
        let iCloud = cloud || folder.path.hasPrefix(Self.home.path+"/Library/Mobile Documents/com~apple~CloudDocs/")
        let fd = open(folder.path,O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw Self.lookupError() }
        defer { close(fd) }
        var root = stat()
        guard fstat(fd,&root) == 0, "\(root.st_dev):\(root.st_ino):\(root.st_birthtimespec.tv_sec)" == id else { throw FolderIssue.changed }
        let files = try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[],options:.skipsHiddenFiles)
        for file in files {
            if cancel() { throw CancellationError() }
            report.found += 1
            let name = file.lastPathComponent
            if ["download","crdownload","partial","part","tmp"].contains(file.pathExtension.lowercased()) { continue }
            var s = stat()
            guard fstatat(fd,name,&s,AT_SYMLINK_NOFOLLOW) == 0 else {
                if errno != ENOENT { throw Self.lookupError() }
                continue
            }
            guard (s.st_mode & S_IFMT) == S_IFREG, s.st_nlink == 1, s.st_uid == getuid() else { continue }
            guard Self.materialized(s.st_flags), file.pathExtension.lowercased() != "icloud" else {
                report.offline += 1
                continue
            }
            if cloud && includeCloud != true { continue }
            guard let values = try? file.resourceValues(forKeys:[.isUbiquitousItemKey,.ubiquitousItemDownloadingStatusKey,.addedToDirectoryDateKey]),
                  (!cloud || values.isUbiquitousItem == true),
                  Self.available(values.isUbiquitousItem,values.ubiquitousItemDownloadingStatus,iCloud:iCloud) else {
                report.offline += 1
                continue
            }
            if volume && (iCloud || values.isUbiquitousItem == true || values.ubiquitousItemDownloadingStatus != nil) &&
                (includeCloud != true || values.isUbiquitousItem != true || values.ubiquitousItemDownloadingStatus != .current) {
                continue
            }
            let prefix = volume ? "volume:"+id+":" : (cloud ? "cloud:" : "")
            let key = prefix + "\(s.st_dev):\(s.st_ino):\(s.st_ctimespec.tv_sec):\(s.st_ctimespec.tv_nsec):\(name)"
            let changed = Date(timeIntervalSince1970:Double(max(s.st_mtimespec.tv_sec,s.st_ctimespec.tv_sec,s.st_birthtimespec.tv_sec))+1)
            let birth = Date(timeIntervalSince1970:Double(s.st_birthtimespec.tv_sec))
            let arrival = trash ? Self.trashArrival(added:values.addedToDirectoryDate,birth:birth,previous:seen[key],now:now,reset:reset) : values.addedToDirectoryDate ?? changed
            if trash { observed[key] = arrival }
            guard Self.eligible(minutes:minutes,now:now,changed:changed,arrival:arrival) else {
                report.waiting += 1
                continue
            }
            do {
                let liveID = try volume ? Self.volumeID(folder) : Self.folderID(folder,trash:trash)
                guard liveID == id else { throw FolderIssue.changed }
                var current = stat()
                guard fstatat(fd,name,&current,AT_SYMLINK_NOFOLLOW) == 0,
                      Self.materialized(current.st_flags), current.st_ino == s.st_ino, current.st_dev == s.st_dev,
                      current.st_ctimespec.tv_sec == s.st_ctimespec.tv_sec,
                      current.st_ctimespec.tv_nsec == s.st_ctimespec.tv_nsec, !cancel() else { continue }
                if trash {
                    guard unlinkat(fd,name,0) == 0 else { throw Self.lookupError() }
                    observed[key] = nil
                    report.bytes += Int64(s.st_blocks)*512
                } else { try move(file) }
                report.completed += 1
            } catch {
                report.failed += 1
                if report.firstFailure == nil { report.firstFailure = error.localizedDescription }
            }
        }
    }
}

// Read-only diagnostics. Finder URLs are data only, never cleanup targets.
struct TrashInventory {
    var candidates = [String:String]()
    var roots = Set<String>()
    var visible = Set<String>()
    var notes = [String]()
    static let drive = CleanRule.home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
    static func source(_ url: URL) -> String {
        let parent = url.deletingLastPathComponent().standardizedFileURL
        if parent.path == CleanRule.bin.path { return "Local" }
        if parent.path == CleanRule.cloudBin.path || parent.pathComponents.starts(with:drive.pathComponents) { return "iCloud" }
        if parent.path.hasPrefix("/Volumes/") { return "Other volumes" }
        return "Other"
    }

    mutating func read(_ root: URL) {
        let path = root.standardizedFileURL.path
        guard roots.insert(path).inserted else { return }
        let label = path == CleanRule.bin.path ? "Local" : path == CleanRule.cloudBin.path ? "iCloud" : "Volume"
        var info = stat()
        guard lstat(path,&info) == 0 else {
            let missing = errno == ENOENT
            if !missing || label != "Volume" { notes.append(label + (missing ? " · not exposed" : " · unavailable")) }
            return
        }
        guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid(),
              root.resolvingSymlinksInPath().path == path,
              let urls = try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:[],options:.skipsHiddenFiles)
        else { notes.append(label+" · inaccessible"); return }
        for url in urls { visible.insert(url.standardizedFileURL.path) }
        notes.append(label+" · "+String(urls.count))
    }

    static func discover() -> TrashInventory {
        var result = TrashInventory()
        result.read(CleanRule.bin)
        result.read(CleanRule.cloudBin)
        var ids = Set([CleanRule.bin,CleanRule.cloudBin].compactMap { try? CleanRule.folderID($0,trash:true) })
        for root in CleanRule.volumeRoots() {
            guard let id = try? CleanRule.volumeID(root), ids.insert(id).inserted else { continue }
            result.read(root)
            if let current = try? CleanRule.volumeID(root), current == id {
                result.candidates[root.path] = id
            }
        }
        return result
    }

    func report(_ response: String?) -> String {
        var lines = ["Visible on disk · "+String(visible.count),notes.joined(separator:"   ")]
        guard let response else {
            return (lines + ["Finder unavailable. Check Automation → QuitPulse → Finder or retry."]).joined(separator:"\n")
        }
        let rows = response.split(whereSeparator:{ $0.isNewline })
        guard let first = rows.first, let total = Int(first), total >= 0 else {
            return (lines + ["Finder count unavailable"]).joined(separator:"\n")
        }
        let urls = rows.dropFirst().compactMap { URL(string:String($0)) }.filter { $0.isFileURL }
        let paths = Set(urls.map { $0.standardizedFileURL.path })
        let matched = visible.intersection(paths).count
        lines.insert("Finder · \(total)   Matched by path · \(matched)",at:0)
        let groups = Dictionary(grouping:urls,by:Self.source)
        if !groups.isEmpty {
            lines.append("Finder locations · "+groups.keys.sorted().map { $0+" "+String(groups[$0]?.count ?? 0) }.joined(separator:" · "))
        }
        if total > urls.count { lines.append("\(total-urls.count) without a file URL") }
        let parents = Set(urls.filter { !visible.contains($0.standardizedFileURL.path) }.map { $0.deletingLastPathComponent().path })
        for parent in parents.sorted().prefix(4) {
            let display = parent.hasPrefix(CleanRule.home.path+"/") ? "~"+String(parent.dropFirst(CleanRule.home.path.count)) : parent
            lines.append("Unmatched location · "+String(display.prefix(160)).components(separatedBy:.controlCharacters).joined(separator:" "))
        }
        if matched < total { lines.append("Unmatched items are outside this scan’s verified paths. No new deletion targets added.") }
        if !urls.isEmpty {
            lines.append("Finder preview · first \(min(5,urls.count))")
            for url in urls.prefix(5) {
                lines.append(String(url.lastPathComponent.prefix(80)).components(separatedBy:.controlCharacters).joined(separator:" "))
            }
        }
        return lines.joined(separator:"\n")
    }
}
