import AppKit
let folder = URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
func color(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat,_ a: CGFloat = 1) -> NSColor {
    NSColor(calibratedRed:r,green:g,blue:b,alpha:a)
}
func path(_ points: [NSPoint], width: CGFloat, shade: NSColor) {
    let p = NSBezierPath()
    p.move(to:points[0])
    for point in points.dropFirst() { p.line(to:point) }
    p.lineWidth = width; p.lineCapStyle = .round; p.lineJoinStyle = .round
    shade.setStroke(); p.stroke()
}
func oval(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ top:NSColor,_ bottom:NSColor) {
    let p = NSBezierPath(ovalIn:NSRect(x:x,y:y,width:w,height:h))
    NSGradient(starting:top,ending:bottom)!.draw(in:p,angle:90)
}
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let transform = NSAffineTransform()
        transform.scale(by:CGFloat(n)/512); transform.concat()
        let tile = NSBezierPath(roundedRect:NSRect(x:20,y:20,width:472,height:472),xRadius:110,yRadius:110)
        NSGradient(starting:color(0.12,0.22,0.39),ending:color(0.025,0.035,0.10))!.draw(in:tile,angle:45)
        NSGraphicsContext.saveGraphicsState()
        tile.addClip()
        for i in 0..<16 {
            let a = CGFloat(i) * .pi / 8
            path([NSPoint(x:256,y:256),NSPoint(x:256+380*cos(a),y:256+380*sin(a))],width:1.5,shade:color(0.36,0.70,0.95,0.22))
        }
        for radius in [72.0,126,182,238,294] {
            let p = NSBezierPath()
            for i in 0...16 {
                let a = CGFloat(i) * .pi / 8
                let pt = NSPoint(x:256+radius*cos(a),y:256+radius*sin(a))
                if i == 0 { p.move(to:pt) } else { p.line(to:pt) }
            }
            p.lineWidth = 1.5; color(0.36,0.70,0.95,0.20).setStroke(); p.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        let legs: [[NSPoint]] = [
            [.init(x:235,y:278),.init(x:192,y:327),.init(x:167,y:411),.init(x:119,y:438)],
            [.init(x:225,y:264),.init(x:154,y:295),.init(x:106,y:365),.init(x:70,y:375)],
            [.init(x:225,y:246),.init(x:147,y:234),.init(x:100,y:173),.init(x:68,y:155)],
            [.init(x:235,y:226),.init(x:184,y:179),.init(x:165,y:105),.init(x:128,y:73)]
        ]
        for mirror in [false,true] {
            for leg in legs {
                let pts = leg.map { NSPoint(x:mirror ? 512-$0.x : $0.x,y:$0.y) }
                path(pts,width:18,shade:color(0.01,0.05,0.12,0.8))
                path(pts,width:12,shade:color(0.20,0.75,0.91))
                path(pts,width:4,shade:color(0.66,0.97,1))
            }
        }
        oval(209,238,94,121,color(0.28,0.86,0.99),color(0.04,0.27,0.54))
        oval(218,203,76,66,color(0.42,0.93,1),color(0.06,0.35,0.65))
        path([.init(x:237,y:323),.init(x:275,y:286)],width:9,shade:color(0.94,0.34,0.46))
        path([.init(x:275,y:323),.init(x:237,y:286)],width:9,shade:color(0.94,0.34,0.46))
        oval(232,223,12,12,.white,color(0.44,0.88,1))
        oval(268,223,12,12,.white,color(0.44,0.88,1))
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
