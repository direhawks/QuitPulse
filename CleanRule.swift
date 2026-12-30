import Foundation
import Darwin

struct CleanRule: Codable {
    static let choices = [15,30,60,360,720,1440]
    static func label(_ minutes:Int) -> String { minutes < 60 ? "\(minutes) min" : "\(minutes/60) h" }
    static let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
    #if CLEAN_TEST
    static let bin = home.appendingPathComponent(".quitpulse-test-"+UUID().uuidString)
    #else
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
            guard folder.path == bin.path else { throw FolderIssue.protectedPath }
        } else { _ = try validate(folder) }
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

    static func local(_ file: URL, flags: UInt32, iCloud: Bool) -> Bool {
        guard materialized(flags), file.pathExtension.lowercased() != "icloud",
              let values = try? file.resourceValues(forKeys:[.isUbiquitousItemKey,.ubiquitousItemDownloadingStatusKey]) else { return false }
        return available(values.isUbiquitousItem,values.ubiquitousItemDownloadingStatus,iCloud:iCloud)
    }

    static func eligible(minutes: Int, now: Date, changed: Date, arrival: Date) -> Bool {
        choices.contains(minutes) && now.timeIntervalSince(max(changed,arrival)) >= Double(minutes)*60
    }

    mutating func scan(now: Date, cancel: () -> Bool, move: (URL) throws -> Void = { try FileManager.default.trashItem(at:$0,resultingItemURL:nil) }) throws -> String {
        let fm = FileManager.default
        let verified = try Self.folderID(url,trash:trash)
        let reset = identity != verified
        if reset {
            // Only the fixed, user-owned Trash may be recreated. Never transfer its old ages.
            guard trash else { throw FolderIssue.changed }
            identity = verified
            seen.removeAll()
        }
        let iCloud = path.hasPrefix(Self.home.path+"/Library/Mobile Documents/com~apple~CloudDocs/")
        let fd = open(path,O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw Self.lookupError() }
        defer { close(fd) }
        var root = stat()
        guard fstat(fd,&root) == 0, "\(root.st_dev):\(root.st_ino):\(root.st_birthtimespec.tv_sec)" == identity else { throw CocoaError(.fileReadNoPermission) }
        let files = try fm.contentsOfDirectory(at:url,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
        var count = 0, failed = 0
        var firstFailure: String?
        var bytes: Int64 = 0
        var observed = [String:Date]()
        for file in files {
            if cancel() { throw CancellationError() }
            let name = file.lastPathComponent
            if ["download","crdownload","partial","part","tmp"].contains(file.pathExtension.lowercased()) { continue }
            var s = stat()
            guard fstatat(fd,name,&s,AT_SYMLINK_NOFOLLOW) == 0 else {
                if errno != ENOENT { throw Self.lookupError() }
                continue
            }
            guard
                  (s.st_mode & S_IFMT) == S_IFREG, s.st_nlink == 1, s.st_uid == getuid(),
                  Self.local(file,flags:s.st_flags,iCloud:iCloud) else { continue }
            let key = "\(s.st_dev):\(s.st_ino):\(s.st_ctimespec.tv_sec):\(s.st_ctimespec.tv_nsec):\(name)"
            let changed = Date(timeIntervalSince1970:Double(max(s.st_mtimespec.tv_sec,s.st_ctimespec.tv_sec,s.st_birthtimespec.tv_sec))+1)
            let added = (try? file.resourceValues(forKeys:[.addedToDirectoryDateKey]))?.addedToDirectoryDate
            let arrival = trash ? max(added ?? .distantPast, seen[key] ?? now) : added ?? changed
            if trash { observed[key] = arrival }
            guard Self.eligible(minutes:minutes,now:now,changed:changed,arrival:arrival) else { continue }
            do {
                guard try Self.folderID(url,trash:trash) == identity else { throw CocoaError(.fileReadNoPermission) }
                var current = stat()
                guard fstatat(fd,name,&current,AT_SYMLINK_NOFOLLOW) == 0,
                      Self.materialized(current.st_flags), current.st_ino == s.st_ino, current.st_dev == s.st_dev,
                      current.st_ctimespec.tv_sec == s.st_ctimespec.tv_sec,
                      current.st_ctimespec.tv_nsec == s.st_ctimespec.tv_nsec, !cancel() else { continue }
                if trash {
                    guard unlinkat(fd,name,0) == 0 else { throw Self.lookupError() }
                    observed[key] = nil
                    bytes += Int64(s.st_blocks)*512
                } else {
                    try move(file)
                }
                count += 1
            } catch {
                failed += 1
                if firstFailure == nil { firstFailure = error.localizedDescription }
            }
        }
        seen = observed
        let size = ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
        let result = trash ? "\(count) deleted · ≈\(size) freed" : "\(count) moved to Trash"
        let waiting = trash && observed.count > failed ? " · \(observed.count - failed) waiting for minimum age" : ""
        let reason = firstFailure.map { " · \(failed) failed · "+$0 } ?? ""
        return (reset ? "Trash recreated · age tracking restarted · " : "") + result + waiting + reason
    }
}
