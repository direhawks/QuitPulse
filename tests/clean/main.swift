import Foundation

let now = Date()
for minutes in CleanRule.choices {
    let edge = now.addingTimeInterval(-60*Double(minutes))
    precondition(CleanRule.eligible(minutes:minutes,now:now,changed:edge,arrival:edge))
    precondition(!CleanRule.eligible(minutes:minutes,now:now,changed:edge,arrival:edge.addingTimeInterval(1)))
    precondition(!CleanRule.eligible(minutes:minutes,now:now,changed:now,arrival:edge))
}
let home = CleanRule.home
for url in [home,CleanRule.bin,home.appendingPathComponent("Library/Caches"),URL(fileURLWithPath:"/System")] {
    precondition(!CleanRule.allowed(url))
}
let fm = FileManager.default
let dir = home.appendingPathComponent("CleanTest-"+UUID().uuidString)
try fm.createDirectory(at:dir,withIntermediateDirectories:false)
defer { try? fm.removeItem(at:dir) }
let file = dir.appendingPathComponent("sample.txt")
try Data([1]).write(to:file)
try Data([2]).write(to:dir.appendingPathComponent("partial.part"))
try fm.createDirectory(at:dir.appendingPathComponent("sub"),withIntermediateDirectories:false)
try fm.createSymbolicLink(at:dir.appendingPathComponent("link"),withDestinationURL:file)
var rule = CleanRule(path:dir.path,identity:try CleanRule.folderID(dir,trash:false),trash:false)
let legacy = try JSONEncoder().encode(rule)
var copy = try JSONDecoder().decode(CleanRule.self,from:legacy)
precondition(copy.minutes == 1440)
for choice in [15,30,60,360,720,1440] {
    copy.minutes = choice
    let restored = try JSONDecoder().decode(CleanRule.self,from:JSONEncoder().encode(copy))
    precondition(restored.interval == Double(choice)*60)
}
var moved = [String]()
_ = try rule.scan(now:now,cancel:{false},move:{ moved.append($0.lastPathComponent) })
precondition(moved.isEmpty)
_ = try rule.scan(now:now.addingTimeInterval(90000),cancel:{false},move:{ moved.append($0.lastPathComponent) })
precondition(moved == ["sample.txt"])
for root in [["Library","Mobile Documents","com~apple~CloudDocs"],
             ["Library","CloudStorage","Dropbox"],
             ["Library","CloudStorage","OneDrive-Personal"],
             ["Library","CloudStorage","GoogleDrive-example"]] {
    precondition((try? CleanRule.cloudPath(root)) == nil)
    precondition((try? CleanRule.cloudPath(root+["Screendumps"])) == true)
    precondition((try? CleanRule.cloudPath(root+[".hidden"])) == nil)
}
for parts in [["Library","Mobile Documents","other","Data"],["Library","CloudStorage","Unknown","Test"],["Applications","Test"]] {
    precondition((try? CleanRule.cloudPath(parts)) == nil)
}
precondition((try? CleanRule.cloudPath(["Downloads"])) == false)
precondition(!CleanRule.materialized(0x40000001))
precondition(CleanRule.materialized(0))
precondition(!CleanRule.available(true,.notDownloaded,iCloud:true))
precondition(!CleanRule.available(nil,nil,iCloud:true))
precondition(CleanRule.available(true,.current,iCloud:true))
precondition(CleanRule.available(false,nil,iCloud:false))
print("AutoClean checks passed")

#if CLEAN_TEST
// Never use the user's actual Trash as a fixture.
let bin = CleanRule.bin
precondition(bin.lastPathComponent.hasPrefix(".quitpulse-test-"))
try fm.createDirectory(at:bin,withIntermediateDirectories:false)
defer { try? fm.removeItem(at:bin) }
let sample = bin.appendingPathComponent("old.txt")
try Data([1]).write(to:sample)
try fm.createDirectory(at:bin.appendingPathComponent("keep"),withIntermediateDirectories:false)
try fm.createSymbolicLink(at:bin.appendingPathComponent("alias"),withDestinationURL:file)
let checkedID = try CleanRule.checkTrashAccess()
let expectedID = try CleanRule.folderID(bin,trash:true)
precondition(checkedID == expectedID && fm.fileExists(atPath:sample.path))
var trash = CleanRule(path:bin.path,identity:"old-folder",trash:true,enabled:true)
trash.minutes = 15
let start = Date().addingTimeInterval(3600)
let born = start.addingTimeInterval(-7200)
let entered = start.addingTimeInterval(-1800)
precondition(CleanRule.trashArrival(added:entered,birth:born,previous:nil,now:start,reset:false) == entered)
for invalid in [nil,born.addingTimeInterval(-1),start.addingTimeInterval(60)] {
    precondition(CleanRule.trashArrival(added:invalid,birth:born,previous:nil,now:start,reset:false) == start)
}
let cloud = CleanRule.cloudBin
precondition(cloud.lastPathComponent.hasPrefix(".quitpulse-cloud-test-"))
try fm.createDirectory(at:cloud,withIntermediateDirectories:false)
defer { try? fm.removeItem(at:cloud) }
let synced = cloud.appendingPathComponent("saved.txt")
try Data([1]).write(to:synced)
var inventory = TrashInventory.discover()
inventory.read(bin)
precondition(inventory.visible.count == 4)
let comparison = inventory.report(["3",sample.absoluteString,synced.absoluteString].joined(separator:"\n"))
precondition(comparison.contains("Matched by path · 2") && comparison.contains("iCloud 1") && comparison.contains("Local 1"))
precondition(comparison.contains("1 without a file URL") && inventory.report(nil).contains("Finder unavailable"))
precondition(inventory.report("0").contains("Finder · 0") && fm.fileExists(atPath:sample.path))
let summary = try trash.scan(now:start,cancel:{false})
precondition(summary.contains("restarted") && trash.seen.count == 1)
precondition(summary.contains("4 found") && summary.contains("3 skipped") && summary.contains("1 waiting") && summary.contains("0 KB freed") && summary.contains("read only"))
trash.includeCloud = true
_ = try trash.scan(now:start.addingTimeInterval(899),cancel:{false})
precondition(fm.fileExists(atPath:sample.path))
let done = try trash.scan(now:start.addingTimeInterval(900),cancel:{false})
precondition(fm.fileExists(atPath:synced.path))
precondition(done.contains("1 deleted") && !fm.fileExists(atPath:sample.path))
precondition(fm.fileExists(atPath:file.path) && fm.fileExists(atPath:bin.appendingPathComponent("keep").path))
let volume = CleanRule.testVolumeBin
precondition(volume.lastPathComponent.hasPrefix(".quitpulse-volume-test-"))
try fm.createDirectory(at:volume,withIntermediateDirectories:false)
defer { try? fm.removeItem(at:volume) }
let candidate = volume.appendingPathComponent("old.txt")
let placeholder = volume.appendingPathComponent("offline.icloud")
try Data([1]).write(to:candidate)
try Data([2]).write(to:placeholder)
try fm.createSymbolicLink(at:volume.appendingPathComponent("link"),withDestinationURL:file)
let discovered = TrashInventory.discover().candidates
precondition(discovered.count == 1 && discovered[volume.path] != nil)
_ = try trash.scan(now:start,cancel:{false})
precondition(fm.fileExists(atPath:candidate.path))
trash.volumeBins = [volume.path:"wrong",dir.path:rule.identity]
let rejected = try trash.scan(now:start,cancel:{false})
precondition(rejected.contains("changed") && fm.fileExists(atPath:candidate.path) && fm.fileExists(atPath:file.path))
trash.volumeBins = discovered
trash = try JSONDecoder().decode(CleanRule.self,from:JSONEncoder().encode(trash))
let initial = Date()
let firstPass = try trash.scan(now:initial,cancel:{false})
precondition(firstPass.contains("Volume: 3 found") && fm.fileExists(atPath:candidate.path))
_ = try trash.scan(now:initial.addingTimeInterval(899),cancel:{false})
precondition(fm.fileExists(atPath:candidate.path))
let finalPass = try trash.scan(now:initial.addingTimeInterval(905),cancel:{false})
precondition(finalPass.contains("1 deleted") && !fm.fileExists(atPath:candidate.path))
precondition(fm.fileExists(atPath:placeholder.path) && fm.fileExists(atPath:file.path))
var wrong = CleanRule(path:dir.path,identity:"old",trash:true)
do {
    _ = try wrong.scan(now:start,cancel:{false})
    fatalError("Unexpected Trash location accepted")
} catch CleanRule.FolderIssue.protectedPath {}
print("Isolated Trash checks passed")
#endif
