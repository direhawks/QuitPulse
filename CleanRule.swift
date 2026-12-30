import Foundation
import Darwin

struct CleanRule: Codable {
    static let choices = [1,6,12,24]
    static let home = FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath()
    static let bin = home.appendingPathComponent(".Trash")
    let path: String
    let identity: String
    let trash: Bool
    var enabled = false
    var hours = 24
    var last: Date?
    var next = Date().addingTimeInterval(86400)
    var seen = [String:Date]()
    var url: URL { URL(fileURLWithPath:path) }
    var name: String { trash ? "Trash" : url.lastPathComponent }
    var interval: TimeInterval { Double(hours)*3600 }

    static func allowed(_ folder: URL) -> Bool {
        let root = home.pathComponents
        let parts = folder.standardizedFileURL.pathComponents
        guard parts.starts(with:root), parts.count > root.count,
              folder.resolvingSymlinksInPath().path == folder.standardizedFileURL.path else { return false }
        let relative = parts.dropFirst(root.count)
        guard !["library","applications"].contains(relative.first?.lowercased() ?? "") else { return false }
        return relative.allSatisfy { !$0.hasPrefix(".") && !["app","bundle","framework","photoslibrary","sparsebundle","pkg"].contains(($0 as NSString).pathExtension.lowercased()) }
    }

    static func folderID(_ folder: URL, trash: Bool) throws -> String {
        guard trash ? folder.path == bin.path : allowed(folder) else { throw CocoaError(.fileReadNoPermission) }
        var s = stat()
        guard lstat(folder.path,&s) == 0, (s.st_mode & S_IFMT) == S_IFDIR, s.st_uid == getuid()
            else { throw CocoaError(.fileReadNoPermission) }
        return "\(s.st_dev):\(s.st_ino):\(s.st_birthtimespec.tv_sec)"
    }

    static func eligible(hours: Int, now: Date, changed: Date, arrival: Date) -> Bool {
        choices.contains(hours) && now.timeIntervalSince(max(changed,arrival)) >= Double(hours)*3600
    }

    mutating func scan(now: Date, cancel: () -> Bool, move: (URL) throws -> Void = { try FileManager.default.trashItem(at:$0,resultingItemURL:nil) }) throws -> String {
        let fm = FileManager.default
        guard try Self.folderID(url,trash:trash) == identity else { throw CocoaError(.fileReadNoPermission) }
        let fd = open(path,O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard fd >= 0 else { throw CocoaError(.fileReadNoPermission) }
        defer { close(fd) }
        var root = stat()
        guard fstat(fd,&root) == 0, "\(root.st_dev):\(root.st_ino):\(root.st_birthtimespec.tv_sec)" == identity else { throw CocoaError(.fileReadNoPermission) }
        let files = try fm.contentsOfDirectory(at:url,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
        var count = 0, failed = 0
        var bytes: Int64 = 0
        var observed = [String:Date]()
        for file in files {
            if cancel() { throw CancellationError() }
            let name = file.lastPathComponent
            if ["download","crdownload","partial","part","tmp"].contains(file.pathExtension.lowercased()) { continue }
            var s = stat()
            guard fstatat(fd,name,&s,AT_SYMLINK_NOFOLLOW) == 0,
                  (s.st_mode & S_IFMT) == S_IFREG, s.st_nlink == 1, s.st_uid == getuid() else { continue }
            let key = "\(s.st_dev):\(s.st_ino):\(s.st_ctimespec.tv_sec):\(s.st_ctimespec.tv_nsec):\(name)"
            let changed = Date(timeIntervalSince1970:Double(max(s.st_mtimespec.tv_sec,s.st_ctimespec.tv_sec,s.st_birthtimespec.tv_sec))+1)
            let added = (try? file.resourceValues(forKeys:[.addedToDirectoryDateKey]))?.addedToDirectoryDate
            let arrival = trash ? max(added ?? .distantPast, seen[key] ?? now) : added ?? changed
            if trash { observed[key] = arrival }
            guard Self.eligible(hours:hours,now:now,changed:changed,arrival:arrival) else { continue }
            do {
                guard try Self.folderID(url,trash:trash) == identity else { throw CocoaError(.fileReadNoPermission) }
                var current = stat()
                guard fstatat(fd,name,&current,AT_SYMLINK_NOFOLLOW) == 0,
                      current.st_ino == s.st_ino, current.st_dev == s.st_dev,
                      current.st_ctimespec.tv_sec == s.st_ctimespec.tv_sec,
                      current.st_ctimespec.tv_nsec == s.st_ctimespec.tv_nsec, !cancel() else { continue }
                if trash {
                    guard unlinkat(fd,name,0) == 0 else { throw CocoaError(.fileWriteNoPermission) }
                    observed[key] = nil
                    bytes += Int64(s.st_blocks)*512
                } else {
                    try move(file)
                }
                count += 1
            } catch { failed += 1 }
        }
        seen = observed
        let size = ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)
        let result = trash ? "\(count) deleted · ≈\(size) freed" : "\(count) moved to Trash"
        return result + (failed > 0 ? " · \(failed) failed" : "")
    }
}
