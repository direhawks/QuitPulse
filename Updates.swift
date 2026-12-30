import Foundation

struct Release:Decodable {
    let tag_name:String
    var version:String { String(tag_name.dropFirst()) }
    static let repo = "/repos/direhawks/quitpulse"
    static let path = repo+"/releases"
    static func valid(_ version:String) -> Bool {
        version.range(of:#"^[0-9]{1,6}\.[0-9]{1,6}(\.[0-9]{1,6})?\z"#,options:.regularExpression) != nil
    }
    func newer(than current:String) -> Bool {
        tag_name.hasPrefix("v") && Self.valid(version) && version.compare(current,options:.numeric) == .orderedDescending
    }
    static func latest(_ api:GitHub) async throws -> Release {
        try await api.get(path+"/latest")
    }
    static func hash(_ data:Data) throws -> String {
        let task = Process(), input = Pipe(), output = Pipe()
        task.executableURL = URL(fileURLWithPath:"/usr/bin/shasum")
        task.arguments = ["-a","256"]
        task.environment = ["PATH":"/usr/bin:/bin","LC_ALL":"C"]
        task.standardInput = input
        task.standardOutput = output
        try task.run()
        try input.fileHandleForWriting.write(contentsOf:data)
        try input.fileHandleForWriting.close()
        task.waitUntilExit()
        let result = String(decoding:output.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
        guard task.terminationStatus == 0, result.count >= 64 else { throw Problem("Could not calculate SHA-256.") }
        return String(result.prefix(64))
    }
    struct Ref:Decodable {
        struct Target:Decodable { let type,sha:String }
        let object:Target
    }
    struct Builds:Decodable {
        struct Build:Decodable {
            let id:Int
            let head_sha,event,path:String
            let head_branch,conclusion:String?
            func matches(_ sha:String) -> Bool {
                head_sha == sha && event == "push" && head_branch == "main" &&
                path == ".github/workflows/mac.yml" && conclusion == "success"
            }
        }
        let workflow_runs:[Build]
    }
    func publication(_ jobs:[Job], digest:String) -> Bool {
        jobs.contains { $0.conclusion == "success" && $0.name == "QuitPulse "+tag_name+" "+digest }
    }
    func releaseBuild(_ api:GitHub) async throws -> (Int,String) {
        let repo = "/repos/direhawks/quitpulse"
        let ref:Ref = try await api.get(repo+"/git/ref/tags/"+tag_name)
        let sha = ref.object.sha
        guard ref.object.type == "commit", sha.range(of:"^[0-9a-f]{40}$",options:.regularExpression) != nil
        else { throw Problem("Invalid QuitPulse tag.") }
        let builds:Builds = try await api.get(repo+"/actions/workflows/mac.yml/runs?event=push&branch=main&head_sha="+sha)
        guard let build = builds.workflow_runs.first(where:{ $0.matches(sha) })
        else { throw Problem("The release has not been verified by GitHub Actions yet. Try again later.") }
        return (build.id,sha)
    }
    func verifiedPackage(_ bytes:Data, jobs:[Job]) throws -> Data {
        guard !bytes.isEmpty, bytes.count <= 50000000,
              publication(jobs,digest:"zip-sha256:" + (try Self.hash(bytes))) else {
            throw Problem("Package verification failed. Your app is unchanged.")
        }
        return bytes
    }

    func package(_ api:GitHub) async throws -> Data {
        guard Self.valid(version), tag_name == "v"+version else { throw Problem("Invalid version.") }
        let (build,_) = try await releaseBuild(api)
        let result:Jobs = try await api.get(Self.repo+"/actions/runs/"+String(build)+"/jobs")
        let jobs = result.jobs
        let url = URL(string:"https://github.com/direhawks/quitpulse/releases/download/"+tag_name+"/QuitPulse-"+version+".zip")!
        let (bytes,response) = try await URLSession.shared.data(from:url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("Package unavailable.") }
        return try verifiedPackage(bytes,jobs:jobs)
    }
    static func run(_ exe:String,_ args:[String], in directory:URL? = nil) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath:exe)
        p.arguments = args
        p.currentDirectoryURL = directory
        p.environment = ["HOME":NSHomeDirectory(),"PATH":"/usr/bin:/bin:/usr/sbin:/sbin","TMPDIR":NSTemporaryDirectory()]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 { throw Problem("QuitPulse could not validate the application bundle.") }
    }
    static func replace(version:String, target:URL, prepare:(URL) throws -> Void) throws -> URL {
        let fm = FileManager.default
        let parent = target.deletingLastPathComponent()
        guard target.pathExtension == "app", fm.isWritableFile(atPath:parent.path),
              !target.path.hasPrefix("/Volumes/"), !target.path.contains("/AppTranslocation/") else {
            throw Problem("Move QuitPulse to a writable Applications folder and try again.")
        }
        let stage = try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:target,create:true)
        defer { try? fm.removeItem(at:stage) }
        try prepare(stage)
        let app = stage.appendingPathComponent("QuitPulse.app")
        let info = app.appendingPathComponent("Contents/Info.plist")
        let plist = try PropertyListSerialization.propertyList(from:Data(contentsOf:info),format:nil) as? [String:Any]
        guard plist?["CFBundleIdentifier"] as? String == "io.github.direhawks.QuitPulse",
              plist?["CFBundleShortVersionString"] as? String == version,
              plist?["CFBundleExecutable"] as? String == "QuitPulse",
              app.resolvingSymlinksInPath().path == stage.resolvingSymlinksInPath().appendingPathComponent("QuitPulse.app").path
        else { throw Problem("Incorrect application or version number.") }
        try run("/usr/bin/codesign",["--verify","--strict","--deep",app.path])
        try run(app.appendingPathComponent("Contents/MacOS/QuitPulse").path,["--smoke-test"])
        let backup = ".QuitPulse-"+UUID().uuidString+".app"
        _ = try fm.replaceItemAt(target,withItemAt:app,backupItemName:backup,options:[.usingNewMetadataOnly,.withoutDeletingBackupItem])
        return parent.appendingPathComponent(backup)
    }
    func install(_ bytes:Data,target:URL) throws -> URL {
        try Self.replace(version:version,target:target) { stage in
            let zip = stage.appendingPathComponent("update.zip")
            try bytes.write(to:zip,options:.withoutOverwriting)
            try Self.run("/usr/bin/ditto",["-x","-k",zip.path,stage.path])
        }
    }

}

struct Job:Decodable { let name:String; let conclusion:String? }
struct Jobs:Decodable { let jobs:[Job] }
struct Problem:LocalizedError {
    let errorDescription:String?
    init(_ message:String) { errorDescription = message }
}
struct GitHub {
    func get<T:Decodable>(_ path:String) async throws -> T {
        let url = URL(string:"https://api.github.com"+path)!
        let (data,response) = try await URLSession.shared.data(from:url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw Problem("GitHub could not provide the release information. Try again later.")
        }
        return try JSONDecoder().decode(T.self,from:data)
    }
}

extension Release {
    static var current:String {
        Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0"
    }
    func applyUpdate(to target:URL) async throws {
        let bytes = try await package(GitHub())
        let old = try install(bytes,target:target)
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath:"/bin/sh")
        helper.arguments = ["-c", """
        while kill -0 "$1" 2>/dev/null; do sleep 0.3; done
        if /usr/bin/open "$2"; then
            /bin/rm -rf "$3"
        else
            /bin/mv "$2" "$2.failed" && /bin/mv "$3" "$2" && /usr/bin/open "$2"
        fi
        ""","quitpulse-relaunch",String(ProcessInfo.processInfo.processIdentifier),target.path,old.path]
        do { try helper.run() }
        catch {
            _ = try FileManager.default.replaceItemAt(target,withItemAt:old)
            throw error
        }
    }
}
