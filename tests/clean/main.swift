import Foundation

let now = Date()
for hours in CleanRule.choices {
    let edge = now.addingTimeInterval(-3600*Double(hours))
    precondition(CleanRule.eligible(hours:hours,now:now,changed:edge,arrival:edge))
    precondition(!CleanRule.eligible(hours:hours,now:now,changed:edge,arrival:edge.addingTimeInterval(1)))
    precondition(!CleanRule.eligible(hours:hours,now:now,changed:now,arrival:edge))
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
var moved = [String]()
_ = try rule.scan(now:now,cancel:{false},move:{ moved.append($0.lastPathComponent) })
precondition(moved.isEmpty)
_ = try rule.scan(now:now.addingTimeInterval(90000),cancel:{false},move:{ moved.append($0.lastPathComponent) })
precondition(moved == ["sample.txt"])
print("AutoClean checks passed")
