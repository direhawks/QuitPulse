import SwiftUI
import AppKit

@MainActor func snapshot(_ pulse:Pulse) {
    NSApp.appearance = NSAppearance(named:.darkAqua)
    pulse.rules = ["com.apple.Preview":1,"com.apple.TextEdit":3]
    pulse.cleaner.sample()
    for tab in [0,1,3,4,2] {
        pulse.tab = tab
        let view = NSHostingView(rootView:PulsePanel(app:pulse))
        let size = view.fittingSize
        precondition(size == NSSize(width:490,height:475))
        let window = NSWindow(contentRect:NSRect(origin:.zero,size:size),styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView = view
        window.orderFrontRegardless()
        view.layoutSubtreeIfNeeded()
        window.display()
        if tab == 2 {
            let bitmap = view.bitmapImageRepForCachingDisplay(in:view.bounds)!
            view.cacheDisplay(in:view.bounds,to:bitmap)
            try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"build/overview.png"))
        }
        window.orderOut(nil)
    }
    exit(0)
}
