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
