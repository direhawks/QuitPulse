import AppKit

// The runner captures only QuitPulse's own menu window, never the desktop.
@MainActor func snapshot(_ pulse:Pulse) {
    NSApp.appearance = NSAppearance(named:.darkAqua)
    pulse.rules = ["com.apple.Preview":1,"com.apple.TextEdit":3]
    pulse.menu.delegate = pulse
    let pid = ProcessInfo.processInfo.processIdentifier
    DispatchQueue.main.asyncAfter(deadline:.now()+0.8) {
        defer { pulse.menu.cancelTracking() }
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly,kCGNullWindowID) as? [[String:Any]] ?? []
        for window in windows where window[kCGWindowOwnerPID as String] as? Int == Int(pid) {
            guard let bounds = window[kCGWindowBounds as String] as? [String:NSNumber],
                  (bounds["Height"]?.intValue ?? 0) > 160,
                  (bounds["Width"]?.intValue ?? 0) > 150,
                  let id = window[kCGWindowNumber as String] as? Int else { continue }
            do {
                try Release.run("/usr/sbin/screencapture",["-x","-o","-l",String(id),"build/overview.png"])
                if let image = NSImage(contentsOfFile:"build/overview.png"), image.size.height > 150 { return }
            } catch { print(error) }
        }
        print("No menu window available")
        exit(1)
    }
    pulse.menu.popUp(positioning:nil,at:NSPoint(x:240,y:650),in:nil)
    exit(FileManager.default.fileExists(atPath:"build/overview.png") ? 0 : 1)
}
