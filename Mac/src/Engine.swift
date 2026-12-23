import AppKit
import PDFKit

struct Failure: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
struct Settings: Equatable, Codable {
    var long = false
    var media = 303
    var copies = 1
    var page = 1
    var x = 0.0
    var y = 0.0
    var top = 0.0
    var bottom = 0.0
    var left = 0.0
    var knife = 0.0
    var cutting = CutMode.roll
    var borderless = true
    var mirror = false
    var grayscale = false
    // Keep 'long' for v0.3 presets. New formats travel with the preset.
    var custom:Paper?
    var paperName:String?
    var material:String?
    var paper:Paper {custom ?? (long ? .large : .small)}
    var baseName:String {Self.stocks[media] ?? tr("Nieznany profil","Unknown profile")}
    var stockTitle:String {baseName}
    var canPresent:Bool {length<=203.2}
    mutating func use(_ value:Paper,name:String?=nil) {
        long = value == .large
        custom = Paper.standard.contains(value) ? nil : value
        paperName=name
        if !canPresent {cutting = .roll}
    }
    var valid: Bool {
        (1...999).contains(copies) && page>0 && Self.stocks[media] != nil &&
        paper.valid && (canPresent || cutting != .present) &&
        Adjustment.allCases.allSatisfy { abs(self[keyPath:$0.key]) <= $0.limit }
    }
    var flip = false
    // At 800 dpi, Windows aligns to 32 pixels. Keep white padding outside
    // the design for borderless output, clip inside for the printable area.
    var width: Int {
        let dots=Int((mm*800/25.4).rounded())
        return borderless ? ((dots+31)/32)*32 : ((dots-113)/32)*32
    }
    var height: Int { Int((length*800/25.4).rounded()) - (borderless ? 0 : 113) }
    var mm:Double {paper.width}
    var length:Double {paper.length}
    var cropInset: Double { borderless ? 0 : 56 }
    var size:String {paper.title}
    static let stocks = [1:"Plain Paper",301:"Glossy Label",302:"Matte Coated Label",303:"Premium Matte Coated Label",304:"Premium Glossy Label"]
    static let profiles=[303,304,302,301,1]
}
struct ResultJob {
    let data: Data
    let preview: CGImage
    let colors: Int
    let reduced: Bool
    let rotated: Bool
    let encodedBytes: Int
}
func shape(_ p: CGPDFPage) -> (Double, Double) {
    let rect = p.getBoxRect(.cropBox)
    let turn = p.rotationAngle % 180 != 0
    return ((turn ? rect.height : rect.width)*25.4/72, (turn ? rect.width : rect.height)*25.4/72)
}
func loadPage(_ url: URL, _ index:Int) throws -> (CGPDFDocument,CGPDFPage) {
    guard let doc=CGPDFDocument(url as CFURL), doc.isUnlocked, doc.allowsPrinting,
          let page=doc.page(at:index) else { throw Failure(tr("Nie można wydrukować wskazanej strony PDF.","Cannot print the selected PDF page.")) }
    return (doc,page)
}
func raster(_ source: LabelSource,_ s: Settings) throws -> ([UInt32],Bool) {
    let (doc,p):(CGPDFDocument,CGPDFPage)
    switch source {
    case .pdf(let url,_): (doc,p)=try loadPage(url,s.page)
    case .proof: (doc,p)=try proofPage(s.paper)
    }
    defer { withExtendedLifetime(doc) {} }
    let (a,b)=shape(p)
    let w=s.width,h=s.height
    guard let rotate=s.paper.rotation(a,b) else {
        throw Failure(String(format:tr("PDF ma %.1f × %.1f mm. Wybierz zgodną rolkę lub sprawdź format strony. Bez automatycznego skalowania.","PDF size is %.1f × %.1f mm. Choose a matching roll or check the page size. No automatic scaling."),a,b))
    }
    var pixels=[UInt32](repeating:0xffffffff,count:w*h)
    let drawW = ((rotate ? b : a)*800/25.4).rounded()
    let drawH = ((rotate ? a : b)*800/25.4).rounded()
    // Non-borderless drivers clip the page instead of scaling it down.
    let inset=s.cropInset
    let target=CGRect(x:-inset,y:Double(h)-drawH+inset,width:drawW,height:drawH)
    try pixels.withUnsafeMutableBytes { raw in
        guard let ctx=CGContext(data:raw.baseAddress,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,
                   space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        else { throw Failure(tr("Nie można utworzyć obrazu.","Could not render the image.")) }
        ctx.setShouldAntialias(false)
        ctx.interpolationQuality = .high
        ctx.clip(to:target)
        if s.mirror {
            ctx.translateBy(x:target.maxX+target.minX,y:0)
            ctx.scaleBy(x:-1,y:1)
        }
        ctx.translateBy(x:target.minX,y:target.minY)
        let bounds=CGRect(x:0,y:0,width:(rotate ? b : a)*72/25.4,height:(rotate ? a : b)*72/25.4)
        ctx.scaleBy(x:target.width/bounds.width,y:target.height/bounds.height)
        ctx.concatenate(p.getDrawingTransform(.cropBox,rect:bounds,rotate:Int32((rotate ? 90 : 0)+(s.flip ? 180 : 0)),preserveAspectRatio:true))
        ctx.drawPDFPage(p)
    }
    try Task.checkCancellation()
    if s.grayscale {
        for i in pixels.indices {
            let rgb=pixels[i]
            let gray=((rgb&255)*54+((rgb>>8)&255)*183+((rgb>>16)&255)*19+128)>>8
            pixels[i]=0xff000000 | gray*0x010101
        }
    }
    return (pixels,rotate)
}

// Palette in RGB byte order. Preserve flat colors exactly when they fit.
// For photographic content split a histogram into weighted color boxes.
struct Indexed {
    var palette:[UInt32]=[0xffffff,0]
    var pixels:[UInt8]
    var reduced=false
    init(_ src:[UInt32]) throws {
        pixels=[UInt8](repeating:0,count:src.count)
        var exact:[UInt32:UInt8]=[0xffffff:0,0:1]
        var last:UInt32=0xffffff, idx:UInt8=0
        for i in src.indices {
            if i & 0xFFFFF == 0 {try Task.checkCancellation()}
            let c=src[i]&0xffffff
            if c != last {
                if let found=exact[c] { idx=found }
                else if palette.count<255 {idx=UInt8(palette.count); exact[c]=idx; palette.append(c)}
                else { reduced=true;break }
                last=c
            }
            pixels[i]=idx
        }
        if reduced {
            palette=[0xffffff,0]
            func bin(_ c:UInt32)->Int { Int(((c>>3)&31) | ((c>>6)&992) | ((c>>9)&31744)) }
            var freq=[Int](repeating:0,count:32768), r=freq,g=freq,b=freq
            for v in src {
                let c=v&0xffffff
                if c==0 || c==0xffffff {continue}
                let i=bin(c)
                freq[i]+=1; r[i]+=Int(c&255);g[i]+=Int((c>>8)&255);b[i]+=Int(c>>16)
            }
            struct Box {
                var ids:[Int]
                var score:Double=0
                var shift=0
                var weight=0
                init(_ a:[Int], _ f:[Int]) {
                    ids=a
                    weight=a.reduce(0){$0+f[$1]}
                    for bit in [0,5,10] {
                        var lo=31,hi=0
                        for i in a {let v=(i>>bit)&31;lo=min(lo,v);hi=max(hi,v)}
                        let metric=Double(hi-lo)*pow(Double(weight),0.32)
                        if metric>score {score=metric;shift=bit}
                    }
                }
            }
            var boxes=[Box(freq.indices.filter{freq[$0]>0},freq)]
            while boxes.count<253,let i=boxes.indices.max(by:{boxes[$0].score<boxes[$1].score}),boxes[i].score>0 {
                let q=boxes.remove(at:i)
                let v=q.ids.sorted{(($0>>q.shift)&31)<(($1>>q.shift)&31)}
                var cut=1,total=freq[v[0]]
                while cut<v.count-1 && total*2<q.weight {total+=freq[v[cut]];cut+=1}
                boxes.append(Box(Array(v[..<cut]),freq));boxes.append(Box(Array(v[cut...]),freq))
            }
            var map=[UInt8](repeating:0,count:32768)
            for box in boxes where box.weight>0 {
                var x=0,y=0,z=0
                for i in box.ids {x+=r[i];y+=g[i];z+=b[i];map[i]=UInt8(palette.count)}
                let n=box.weight
                palette.append(UInt32(x/n) | UInt32(y/n)<<8 | UInt32(z/n)<<16)
            }
            for i in src.indices {
                if i & 0xFFFFF == 0 {try Task.checkCancellation()}
                let c=src[i]&0xffffff
                pixels[i] = c==0xffffff ? 0 : (c==0 ? 1 : map[bin(c)])
            }
        }
        guard pixels.contains(where:{$0 != 0}) else { throw Failure(tr("Pusta strona. Wybierz stronę z grafiką.","Blank page. Select a page containing artwork.")) }
    }

    func image(w:Int,h:Int) throws -> CGImage {
        var table=[UInt8]()
        for c in palette {table += [UInt8(c&255),UInt8((c>>8)&255),UInt8(c>>16)]}
        guard let space=CGColorSpace(indexedBaseSpace:CGColorSpace(name:CGColorSpace.sRGB)!,last:palette.count-1,colorTable:&table),
              let provider=CGDataProvider(data:Data(pixels) as CFData),
              let cg=CGImage(width:w,height:h,bitsPerComponent:8,bitsPerPixel:8,bytesPerRow:w,space:space,
                             bitmapInfo:[],provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)
        else { throw Failure(tr("Błąd podglądu.","Preview error.")) }
        return cg
    }
}

extension Array where Element==UInt8 {
    mutating func u16(_ n:Int) {append(UInt8(n>>8)); append(UInt8(n&255))}
    mutating func u32(_ n:Int) {u16(n>>16);u16(n&65535)}
    mutating func put(_ at:Int,_ n:Int) {
        let v=UInt32(bitPattern:Int32(n))
        for i in 0..<4 {self[at+i]=UInt8(truncatingIfNeeded:v>>(24-8*i))}
    }
    mutating func padForTerminator(following:Int=0) {
        switch (count+following)%4 {
        case 0: self += [128,191,255]
        case 1: self += [128,127]
        case 2: self += [128,223,2,255,255]
        default: break
        }
    }
    mutating func endLine() {
        padForTerminator()
        append(0)
    }
    mutating func whiteSuffix(_ n:Int) {
        // Both captured sizes finish a changed white suffix with an
        // aligned, single-entry white block and an implicit color.
        self += [128,48,128,56]
        padForTerminator(following:11)
        self += [128,224,0,4,255,255,255,255,129]
        u16(n)
    }
}

extension Indexed {
    // Zx uses two distinct states in the reference jobs: the first marked
    // row is self-contained (09), then 0b/35 enables line references.
    func encode(w:Int,h:Int) throws -> [UInt8] {
        var out:[UInt8]=[128,128,8,128,129,4,128,209,4,255,255,255,255]
        var first=true, follow=false, previousMarked=false
        var band = -1
        for y in 0..<h {
            if y%128==0 {try Task.checkCancellation()}
            if follow {out += [128,11,128,53];follow=false}
            let start=y*w, stop=start+w
            var end=stop
            while end>start && pixels[end-1]==0 {end-=1}
            if end>start {
                if band != y/512 {
                    band=y/512
                    // Only load the palette prefix required by this band.
                    let last=min(h,(band+1)*512)*w
                    let count=Int(pixels[start..<last].max()!)+1
                    out += [128,18,128,192,2]
                    out.u16(count)
                    out += [128,224]
                    out.u16(4*count)
                    for c in palette.prefix(count) {
                        out += [UInt8(c&255),UInt8((c>>8)&255),UInt8(c>>16),255]
                    }
                }
                // Encode short runs of black using the two-color mode seen
                // in the first marked line of C. Other rows use normal indices.
                let binary = first && !pixels[start..<end].contains(where:{$0>1})
                    && pixels[start..<end].drop(while:{$0==0}).contains(0)
                if first {out += [128,9]; first=false;follow=true}
                if binary {out += [128,195,2,0,1,128,65]}
                // Following a marked row, cover the ENTIRE line, including
                // the trailing white pixels. Blank lines reset the reference.
                let limit=previousMarked ? stop : end
                var i=start
                while i<limit {
                    var j=i
                    if previousMarked {
                        while j<limit && pixels[j]==pixels[j-w] {j+=1}
                    }
                    if j-i>=4 {
                        let n=j-i
                        if n<127 {out.append(UInt8(n))}
                        else {out.append(127);out.u16(n)}
                    } else {
                        j=i+1
                        while j<limit && pixels[j]==pixels[i] {j+=1}
                        var n=j-i
                        let color=pixels[i]
                        if previousMarked && color==0 && j==stop && n>126 {
                            out.whiteSuffix(n)
                        } else if binary && (n<=126 || color==1) {
                            let base = color==0 ? 256 : 192
                            while n>0 {
                                let part=min(62,n)
                                out.append(UInt8(base-part));n-=part
                            }
                        } else {
                            if n<=126 {out.append(UInt8(256-n))}
                            else {out.append(129);out.u16(n)}
                            out.append(color)
                        }
                    }
                    i=j
                }
            }
            previousMarked = end>start
            out.endLine()
            if out.count>11_000_000 {throw Failure(tr("Zbyt złożony obraz dla próbnej wersji. Uprość tło lub wybierz projekt z mniejszą liczbą przejść tonalnych.","The image exceeds the encoded size limit. Simplify the background or use fewer gradients."))}
        }
        return out
    }
}

// Keep the profile block and all calibrated printer defaults intact.
// The document, page and image headers contain 12-byte integer fields.
func jobHeader(_ s:Settings,_ resources:URL) throws -> [UInt8] {
    guard s.valid else {throw Failure(tr("Sprawdź format, tryb cięcia i przesunięcia.","Check the size, cutting mode and offsets."))}
    var data=[UInt8](try Data(contentsOf:resources.appendingPathComponent("\(s.paper == .large ? 110 : 100)-\(s.media).hdr")))
    let page=data.count-224
    let image=page+148
    let error=Failure(tr("Nieprawidłowy szablon drukarki.","Invalid printer template."))
    guard page>77000, data[page+7]==2, data[image+7]==13,
          data[11]==0,data[15]==9,data[19]==90 else {throw error}
    func field(_ base:Int, _ key:Int, _ value:Int, replace:Int?=nil) throws {
        for i in 0..<Int(data[base+11]) {
            let item=base+16+i*12
            guard item+12<=data.count,data[item+3]==12 else {throw error}
            if Int(data[item+4])*256+Int(data[item+5])==key {
                if let new=replace {
                    data[item+4]=UInt8(new>>8)
                    data[item+5]=UInt8(new&255)
                }
                data.put(item+8,value)
                return
            }
        }
        throw error
    }
    if s.cutting == .present {
        try field(4,0x8402,1,replace:0x8500)
    }
    try field(page,4,s.copies)
    let offsetX = s.borderless ? 8 : -72
    let offsetY = (s.paper == .large ? -4 : -2) - (s.borderless ? 0 : 56)
    try field(page,10,offsetX+Int((s.x*800/25.4).rounded()))
    try field(page,11,offsetY+Int((s.y*800/25.4).rounded()))
    if s.custom != nil {
        // User-defined size family observed in sample D.
        try field(page,3,512)
    } else if !s.long && (s.cutting == .present || !s.borderless) {
        try field(page,3,515)
    }
    // Sample K maps the four controls to tenths of a millimeter.
    // Preserve the actual Windows value for the calibrated knife setting in C/D.
    func tenths(_ mm:Double) -> Int { Int((mm*10).rounded()) }
    try field(4,0x8503,s.borderless ? tenths(s.top) : 0)
    try field(4,0x8504,s.borderless ? tenths(s.bottom) : 0)
    try field(4,0x8501,s.borderless ? tenths(s.left) : 0)
    try field(4,0x850b,s.knife == -1.5 ? -14 : tenths(s.knife))
    for start in [page,image] {
        try field(start,12,s.width)
        try field(start,13,s.height)
    }
    if !s.borderless {
        guard data[24...25].elementsEqual([0,0x72]) else {throw error}
        data.removeSubrange(20..<32)
        data.put(4,112)
        data.put(12,8)
        data[17]=96
    }
    return data
}

struct Artwork {
    let image:CGImage
    let stream:[UInt8]
    let colors:Int
    let reduced:Bool
    let rotated:Bool
}

func renderArtwork(_ request:PreviewRequest) throws -> Artwork {
    let s=request.settings
    guard s.valid else {throw Failure(tr("Nieprawidłowe ustawienia.","Invalid settings."))}
    let (src,rotated)=try raster(request.source,s)
    let bitmap=try Indexed(src)
    try Task.checkCancellation()
    let stream=try bitmap.encode(w:s.width,h:s.height)
    let image=try bitmap.image(w:s.width,h:s.height)
    return Artwork(image:image,stream:stream,colors:bitmap.palette.count,reduced:bitmap.reduced,rotated:rotated)
}

func assembleJob(_ s:Settings,_ resources:URL,_ art:Artwork) throws -> ResultJob {
    var data=try jobHeader(s,resources)
    let stream=art.stream
    data.u32(16+stream.count);data.u32(14);data.u32(stream.count)
    data += [0,0,90,90]; data += stream
    for end in [3,1] {data.u32(16);data.u32(end);data.u32(0);data += [0,0,90,90]}
    return ResultJob(data:Data(data),preview:art.image,colors:art.colors,reduced:art.reduced,rotated:art.rotated,encodedBytes:stream.count)
}

func makeJob(_ url:URL,_ s:Settings,_ resources:URL) throws -> ResultJob {
    try assembleJob(s,resources,renderArtwork(PreviewRequest(.pdf(url,UUID()),s)))
}
