import AppKit

let folder=URL(fileURLWithPath:CommandLine.arguments[1])
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let n=size*scale
        let image=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:n,pixelsHigh:n,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let context=NSGraphicsContext(bitmapImageRep:image)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=context
        let cg=context.cgContext
        cg.scaleBy(x:CGFloat(n)/1024,y:CGFloat(n)/1024)
        func color(_ rgb:Int)->NSColor {
            NSColor(srgbRed:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
        }
        func box(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ radius:Int,_ rgb:Int) {
            color(rgb).setFill()
            NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:CGFloat(radius),yRadius:CGFloat(radius)).fill()
        }
        let base=NSBezierPath(roundedRect:NSRect(x:88,y:88,width:848,height:848),xRadius:196,yRadius:196)
        cg.setShadow(offset:CGSize(width:0,height:-10),blur:20,color:color(0x003545).withAlphaComponent(0.25).cgColor)
        color(0x00798B).setFill();base.fill()
        cg.setShadow(offset:.zero,blur:0,color:nil)
        NSGradient(starting:color(0x006076),ending:color(0x17CABF))!.draw(in:base,angle:73)
        box(310,573,404,217,35,0xF9FFFF)
        box(207,360,610,293,70,0xE2F8F9)
        box(266,393,492,108,43,0x07384D)
        box(310,224,404,225,26,0xFFFFFF)
        box(680,553,65,33,16,0x00848D)
        for (i,c) in [0x00BDEA,0xF03C88,0xFFD343,0x112A3A].enumerated() {
            box(356+i*81,300,67,81,10,c)
        }
        NSGraphicsContext.restoreGraphicsState()
        let suffix=scale==2 ? "@2x" : ""
        try image.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
