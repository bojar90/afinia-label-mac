import CoreGraphics
import CoreText
import Foundation

// Produce a single vector page in physical units. It is rendered through the
// same PDF, palette and Zx path as a production label and never saved to disk.
func proofPage(_ paper:Paper) throws -> (CGPDFDocument,CGPDFPage) {
    let mm=72.0/25.4
    let w=paper.width,h=paper.length
    var bounds=CGRect(x:0,y:0,width:w*mm,height:h*mm)
    let bytes=NSMutableData()
    let failure=Failure(tr("Nie można przygotować wydruku próbnego.","Unable to prepare the test print."))
    guard let sink=CGDataConsumer(data:bytes),let ctx=CGContext(consumer:sink,mediaBox:&bounds,nil) else {throw failure}
    ctx.beginPDFPage(nil)
    ctx.scaleBy(x:mm,y:mm)
    let black=CGColor(srgbRed:0,green:0,blue:0,alpha:1)
    func line(_ x:Double,_ y:Double,_ dx:Double,_ dy:Double,_ weight:Double=0.18) {
        ctx.setStrokeColor(black);ctx.setLineWidth(weight)
        ctx.move(to:CGPoint(x:x,y:y));ctx.addLine(to:CGPoint(x:x+dx,y:y+dy))
        ctx.strokePath()
    }
    func label(_ text:String,_ x:Double,_ y:Double,_ size:Double,_ bold:Bool=false) {
        let font=CTFontCreateWithName((bold ? "Helvetica-Bold":"Helvetica") as CFString,size,nil)
        let attr=NSAttributedString(string:text,attributes:[
            NSAttributedString.Key(kCTFontAttributeName as String):font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):black])
        let row=CTLineCreateWithAttributedString(attr)
        let width=CTLineGetTypographicBounds(row,nil,nil,nil)
        ctx.textMatrix = .identity
        ctx.textPosition=CGPoint(x:x-width/2,y:y-size*0.35)
        CTLineDraw(row,ctx)
    }
    // Keep the frame clear of the liner even with the usual horizontal shift.
    let inset=5.5, arm=min(4,h/14)
    for x in [inset,w-inset] {
        for y in [inset,h-inset] {
            line(x,y,x<w/2 ? arm : -arm,0)
            line(x,y,0,y<h/2 ? arm : -arm)
        }
        line(x,h/2,x<w/2 ? 2 : -2,0)
    }
    let cx=w/2,cy=h/2
    let unit=min(1,(w-16)/65,(h-10)/61)
    if h>=42 {
        label("L801   /   TEST",cx,cy+unit*26,3.8*unit,true)
        label(paper.title,cx,cy+unit*19,4.6*unit,true)
    }
    let colors:[(Double,Double,Double,String)]=[(0,1,1,"C"),(1,0,1,"M"),(1,1,0,"Y"),(0,0,0,"K")]
    let pitch=min(14,(w-17)/4)
    let bar=min(9,pitch*0.80,h*0.13)
    let barY=cy+min(4,h*0.04)
    for (i,c) in colors.enumerated() {
        let x=cx+(Double(i)-1.5)*pitch
        ctx.setFillColor(CGColor(srgbRed:c.0,green:c.1,blue:c.2,alpha:1))
        ctx.fill(CGRect(x:x-bar/2,y:barY,width:bar,height:bar))
        label(c.3,x,barY-2.2,min(3,pitch/3),true)
    }
    if h>=52 {
        for i in 0..<10 {
            let shade=Double(i)/10
            ctx.setFillColor(gray:shade,alpha:1)
            ctx.fill(CGRect(x:cx+Double(i-5)*pitch*0.36,y:cy-9,width:pitch*0.36,height:4))
        }
    }
    let ruler=w>=68 ? 50 : 20
    let y=cy-min(23,(h-12)*0.41)
    let x=cx-Double(ruler)/2
    line(x,y,Double(ruler),0)
    for i in 0...ruler {
        line(x+Double(i),y,0,i%10==0 ? 2.4 : (i%5==0 ? 1.7 : 0.9),0.13)
    }
    label("\(ruler) mm",cx,y-2.8,2.6,true)
    ctx.endPDFPage();ctx.closePDF()
    guard let source=CGDataProvider(data:bytes),let doc=CGPDFDocument(source),
          let page=doc.page(at:1) else {throw failure}
    return (doc,page)
}
