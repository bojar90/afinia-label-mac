import AppKit
@main struct Checks {
    static func main() throws {
        let fm=FileManager.default
        let scratch=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:scratch,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:scratch)}
        // Generate disposable inputs. Synthetic tables must never reach a printer.
        let resources=scratch.appendingPathComponent("profiles")
        let folder=scratch.appendingPathComponent("test/drvProfiles")
        try fm.createDirectory(at:folder,withIntermediateDirectories:true)
        func numbers(_ n:Int) -> String {(0..<n).map { String($0 % 251) }.joined(separator:" ")}
        for name in Settings.stocks.values {
            let stock=["Premium Matte Coated Label":"Matte Coated Paper","Premium Glossy Label":"Premium Gloss Label"][name] ?? name
            let stub="""
            <?xml version="1.0"?><test>
            <substrate value="\(stock)"/><printMode value="best"/>
            <lutArray format="BGR17CMYK">\(numbers(19652))</lutArray>
            <ditherArray index="1">\(numbers(50176))</ditherArray>
            <ditherArray index="2">\(numbers(7168))</ditherArray></test>
            """
            try Data(stub.utf8).write(to:folder.appendingPathComponent("AFINIAL801\(name).1600x1600.color.icm"))
        }
        try Profiles.install(from:folder,to:resources)
        let archive=scratch.appendingPathComponent("test.zip")
        let zip=Process()
        zip.executableURL=URL(fileURLWithPath:"/usr/bin/zip")
        zip.currentDirectoryURL=scratch
        zip.arguments=["-qr",archive.path,"test/drvProfiles"]
        try zip.run()
        zip.waitUntilExit()
        precondition(zip.terminationStatus==0)
        let secondImport=scratch.appendingPathComponent("zip-import")
        try Profiles.install(from:archive,to:secondImport)
        for large in [true,false] {
            for code in Settings.profiles {
                var choice=Settings()
                choice.long=large
                choice.media=code
                let header=try jobHeader(choice,resources)
                let other=try jobHeader(choice,secondImport)
                precondition(header==other && header.starts(with:"JZJZ".utf8))
                let nameLength=Settings.stocks[code]!.utf8.count
                precondition(header.count==77698 + 2 * nameLength)
                choice.borderless=false
                let inset=try jobHeader(choice,resources)
                precondition(inset.count==header.count-12)
            }
        }
        do {
            try Profiles.install(from:resources,to:secondImport)
            fatalError("Missing ICM data accepted")
        } catch {precondition(Profiles.complete(secondImport))}
        print("Synthetic folder and ZIP imports, 10 headers, failed import recovery OK")
        func fixture(_ name:String,_ paper:Paper) -> URL {
            let file=scratch.appendingPathComponent(name+".pdf")
            var rect=CGRect(x:0,y:0,width:paper.width*72/25.4,height:paper.length*72/25.4)
            let pdf=CGContext(file as CFURL,mediaBox:&rect,nil)!
            for n in [12,24] {
                pdf.beginPDFPage(nil)
                pdf.setFillColor(red:0,green:0.65,blue:0.8,alpha:1)
                pdf.fill(rect.insetBy(dx:CGFloat(n),dy:12))
                pdf.endPDFPage()
            }
            pdf.closePDF()
            return file
        }
        let small=fixture("small",.small),large=fixture("large",.large)
        if CommandLine.arguments.contains("--ui") {
            let ui=URL(fileURLWithPath:fm.currentDirectoryPath).appendingPathComponent("tmp/ui")
            try fm.createDirectory(at:ui,withIntermediateDirectories:true)
            try Data(contentsOf:small).write(to:ui.appendingPathComponent("fixture.pdf"))
            for entry in try fm.contentsOfDirectory(at:resources,includingPropertiesForKeys:nil) {
                try Data(contentsOf:entry).write(to:ui.appendingPathComponent(entry.lastPathComponent))
            }
        }
        func checkJob(_ s:Settings) throws {
            let job=try makeJob(s.long ? large : small,s,resources)
            let header=try jobHeader(s,resources)
            precondition(job.data.starts(with:header) && job.data.count==header.count+48+job.encodedBytes)
        }
        precondition(Kind.tabs == [.label,.preset,.paper])
        var proof=Settings()
        proof.page=4;proof.copies=500
        let minPaper=Paper(width:50.8,length:25.4)
        for (key,format) in [("min",minPaper),("short",Paper.small),("long",Paper.large)] {
            proof.use(format)
            let request=PreviewRequest(.proof,proof)
            precondition(request.settings.page==1 && request.settings.copies==1)
            let art=try renderArtwork(request)
            let result=try assembleJob(request.settings,resources,art)
            precondition(result.data.count > result.encodedBytes)
            precondition(art.colors>=(key=="min" ? 5 : 10) && art.image.width==proof.width && art.image.height==proof.height)
        }
        let input=LabelSource.pdf(small,UUID())
        var settings=Settings()
        let normal=PreviewRequest(input,settings)
        settings.copies=18;settings.media=301;settings.x=1.5;settings.cutting = .present
        precondition(normal.sameImage(as:PreviewRequest(input,settings)))
        settings.mirror=true
        precondition(!normal.sameImage(as:PreviewRequest(input,settings)))
        precondition(!normal.sameImage(as:PreviewRequest(.proof,Settings())))
        print("Single-copy proof and preview cache keys OK")
        var s=Settings(); s.x=0; s.knife=0
        try checkJob(s)
        var k=s
        k.top=0.5;k.bottom=1;k.left=1.5;k.knife=2
        try checkJob(k)
        k.borderless=false
        k.knife = -2.0
        try checkJob(k)
        s.y=1
        try checkJob(s)
        s.y=0;s.cutting = .present
        try checkJob(s)
        s.borderless=false
        try checkJob(s)
        s.long=true
        precondition(!s.valid)
        s.cutting = .roll
        try checkJob(s)
        s.long=false
        try checkJob(s)
        s.borderless=true
        s.grayscale=true;s.mirror=true
        try checkJob(s)
        s.copies=500;s.page=2;s.knife = -1.5
        let config=Preset("Test",s)
        let stored=try JSONDecoder().decode(Preset.self,from:JSONEncoder().encode(config))
        s.copies=1;s.page=1
        precondition(stored.settings==s)
        precondition(parseMM("−2,20",.x) == -2.2 && parseMM("+1.50",.knife)==1.5)
        precondition(parseMM("13",.knife)==nil && parseMM("x",.x)==nil)
        print("Presets, offset validation and Print and Present length guard OK")
        precondition(Printer.validIP("192.168.10.3") && Printer.validIP("10.13.4.4") && Printer.validIP("172.31.0.1"))
        for bad in ["127.0.0.1","172.32.0.1","192.168.1.400","https://10.1.1.1","10.1.01.4","10.0.1.2:9100",""] {
            precondition(!Printer.validIP(bad))
        }
        let statusHTML="<p>Printer Model:</p>Afinia L801 <b>Print engine ID:</b> ABC123 Firmware version: 123 Printer status: Printer Online Printed length:"
        let panel=try Panel(html:statusHTML)
        precondition(panel.id=="ABC123" && panel.state == .ready)
        for other in ["L701","L801 Plus","L801 Pro","L901"] {
            precondition((try? Panel(html:statusHTML.replacingOccurrences(of:"L801",with:other)))==nil)
        }
        let device=Printer(name:"Test",ip:"10.0.0.2",id:panel.id)
        let second=Printer(name:"Test 2",ip:"10.0.0.3",id:"XYZ123")
        precondition((try? panel.checked(device)) == .ready && (try? panel.checked(second)) == nil)
        let bookURL=scratch.appendingPathComponent("printers.json")
        var book=try PrinterBook.load(from:bookURL)
        precondition(book.active==nil)
        try book.pair(device);try book.pair(second)
        precondition(book.active==second && book.list.count==2)
        do {
            try book.pair(Printer(name:"Other",ip:second.ip,id:device.id))
            fatalError("IP conflict accepted")
        } catch {precondition(book.active==second)}
        book.select(device);try book.save(to:bookURL)
        var again=try PrinterBook.load(from:bookURL)
        precondition(book==again && again.active==device)
        again.forget(device)
        precondition(again.active==nil && again.list.count==1)
        let priorURL=scratch.appendingPathComponent("Version05")
        try fm.createDirectory(at:priorURL,withIntermediateDirectories:true)
        let oldLabel=Entry(kind:.label,name:"Etykieta",settings:Settings(),original:"Wzorzec.pdf")
        let priorData=try JSONEncoder().encode([oldLabel])
        try priorData.write(to:priorURL.appendingPathComponent("Biblioteka.json"))
        var managed=Catalog(root:priorURL)
        try managed.load()
        let defaults=managed.items(.preset)
        precondition(defaults.count==3 && defaults.map{$0.settings.paper} == [.small,.small,.large])
        precondition(defaults.map{$0.settings.cutting} == [.roll,.present,.roll])
        let firstId=defaults[0].id
        var modified=defaults[0].settings
        modified.x=1.2;modified.media=304;modified.copies=85;modified.page=4
        try managed.editPreset(firstId,name:"Rolka",settings:modified)
        try managed.editPreset(firstId,name:"Wariant",settings:modified,copy:true)
        try managed.movePreset(firstId,by:1)
        try managed.load()
        let edited=managed.items(.preset)
        precondition(edited.count==4 && edited[1].id==firstId && edited[0].id != firstId)
        precondition(edited[1].settings.page==1 && edited[1].settings.copies==1 && edited[1].settings.x==1.2)
        precondition(edited[0].name=="Wariant" && edited[1].name=="Rolka")
        do {
            try managed.editPreset(firstId,name:"wariant",settings:modified)
            fatalError("Duplicate preset accepted")
        } catch {precondition(managed.items(.preset)[1].name=="Rolka")}
        for entry in edited {try managed.remove(entry)}
        var nextLaunch=Catalog(root:priorURL)
        try nextLaunch.load()
        precondition(nextLaunch.items(.preset).isEmpty && nextLaunch.entries.count==1)
        precondition(nextLaunch.entries[0].id==oldLabel.id && nextLaunch.entries[0].settings==oldLabel.settings)
        print("v0.5 migration, rename, copy, reorder, persistent deletion and snapshots OK")
        let source=scratch.appendingPathComponent("Nowy.pdf")
        try fm.copyItem(at:small,to:source)
        var library=Catalog(root:scratch.appendingPathComponent("Library"))
        let old=Preset("Wersja 0.3",Settings())
        try library.load(legacy:JSONEncoder().encode([old]))
        precondition(library.items(.preset).first?.settings == Settings())
        var test=Settings()
        test.page=2;test.copies=37;test.material="Folia";test.media=1
        let label=Entry(kind:.label,name:"Test PDF",settings:test,original:"Nowy.pdf")
        try library.save(label,from:source)
        let preset=Entry(kind:.preset,name:"Test",settings:test)
        try library.save(preset)
        let base=Entry(kind:.stock,name:"Folia",settings:test)
        try library.save(base)
        var compatibility=Catalog(root:library.root)
        try compatibility.load()
        precondition(compatibility.items(.stock).first?.name==base.name)
        try library.remove(base)
        try fm.removeItem(at:source)
        var reloaded=Catalog(root:library.root)
        try reloaded.load()
        let item=reloaded.items(.label)[0]
        let count=try reloaded.open(item)
        precondition(count==2 && item.settings.page==2 && item.settings.copies==1 && item.settings.material=="Folia")
        precondition(item.matches("folia") && item.matches("nowy") && item.matches("TEST"))
        precondition(reloaded.items(.preset).count==5 && reloaded.items(.preset)[0].settings.page==1)
        let replacement=Entry(kind:.label,name:label.name,settings:test,original:label.original)
        do {
            try reloaded.save(replacement,from:large,replacing:item.id)
            fatalError("Mismatched PDF accepted")
        } catch {precondition(reloaded.items(.label)[0].id==item.id)}
        try reloaded.save(replacement,from:reloaded.pdf(item.id),replacing:item.id)
        let updated=try reloaded.open(replacement)
        precondition(updated==2 && reloaded.items(.label).count==1)
        try reloaded.remove(replacement)
        precondition(reloaded.items(.label).isEmpty)
        let wide=Paper(width:80,length:60),portrait=Paper(width:60,length:80)
        precondition(Paper.parse("50,80")==50.8 && Paper.parse("6x")==nil)
        precondition(!Paper(width:50,length:80).valid && !Paper(width:80,length:1017).valid)
        precondition(Paper(width:215.9,length:1016).valid)
        test.use(wide);test.page=1;test.copies=1
        try reloaded.save(Entry(kind:.paper,name:"Szeroka",settings:test))
        try library.load()
        precondition(library.papers.contains(wide))
        var bounds=CGRect(x:0,y:0,width:80*72.0/25.4,height:60*72.0/25.4)
        let pdf=CGContext(source as CFURL,mediaBox:&bounds,nil)!
        pdf.beginPDFPage(nil);pdf.setFillColor(gray:0,alpha:1)
        pdf.fill(bounds.insetBy(dx:18,dy:12));pdf.endPDFPage();pdf.closePDF()
        for (_,format,margins) in [("wide",wide,false),("turned",portrait,false),("inset",wide,true)] {
            test.use(format);test.borderless = !margins
            let job=try makeJob(source,test,resources)
            precondition(job.rotated == (format==portrait))
            precondition(job.encodedBytes>0)
        }
        test.cutting = .present;test.use(Paper(width:62.5,length:203.2))
        precondition(test.cutting == .present)
        test.use(Paper(width:62.5,length:203.21))
        precondition(test.cutting == .roll)
        print("Library import, independent PDF, replacement, search, roll selection and custom sizes OK")
    }
}
