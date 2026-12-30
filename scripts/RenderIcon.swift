import AppKit

#if !CODEQL
@main
#endif
struct IconWriter {
    static func main() throws {
        for size in [16,32,128,256,512] {
            for scale in [1,2] {
                let px = size * scale
                let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:px,pixelsHigh:px,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:bitmap)!
                drawQ(NSRect(x:0,y:0,width:CGFloat(px),height:CGFloat(px)),template:false)
                NSGraphicsContext.restoreGraphicsState()
                let suffix = scale == 2 ? "@2x" : ""
                let name = "icon_\(size)x\(size)\(suffix).png"
                try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(name))
            }
        }
    }
}
