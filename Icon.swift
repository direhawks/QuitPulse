import AppKit

func drawQ(_ rect: NSRect, template: Bool) {
    guard let c = NSGraphicsContext.current?.cgContext else { return }
    c.saveGState()
    defer { c.restoreGState() }
    c.translateBy(x: rect.minX, y: rect.minY)
    c.scaleBy(x: rect.width/100, y: rect.height/100)
    let space = CGColorSpaceCreateDeviceRGB()
    func gradient(_ first: CGColor, _ last: CGColor) {
        let g = CGGradient(colorsSpace:space, colors:[first,last] as CFArray, locations:nil)!
        c.drawLinearGradient(g,start:CGPoint(x:18,y:87),end:CGPoint(x:82,y:13),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    }
    if !template {
        c.addPath(CGPath(roundedRect:CGRect(x:6,y:6,width:88,height:88),cornerWidth:20,cornerHeight:20,transform:nil))
        c.clip()
        gradient(CGColor(red:0.045,green:0.09,blue:0.22,alpha:1),CGColor(red:0,green:0.01,blue:0.065,alpha:1))
    } else {
        c.translateBy(x:-18,y:-16)
        c.scaleBy(x:1.36,y:1.36)
    }
    c.setLineCap(.round)
    c.setLineWidth(template ? 9 : 8)
    c.addArc(center:CGPoint(x:46,y:53),radius:24,startAngle:1.63 * .pi,endAngle:3.37 * .pi,clockwise:false)
    c.move(to:CGPoint(x:48,y:48))
    c.addLine(to:CGPoint(x:48,y:26))
    c.move(to:CGPoint(x:63,y:36))
    c.addLine(to:CGPoint(x:75,y:24))
    c.replacePathWithStrokedPath()
    c.clip()
    if template {
        c.setFillColor(CGColor(gray:0,alpha:1))
        c.fill(CGRect(x:0,y:0,width:100,height:100))
    } else {
        gradient(CGColor(red:0.52,green:1,blue:0.73,alpha:1),CGColor(red:0,green:0.94,blue:1,alpha:1))
    }
}
