import SwiftUI
import UniformTypeIdentifiers

@main struct LabelStudio: App {
    var body: some Scene {
        Window("L801 Studio 0.7",id:"l801") { Studio() }
            .windowResizability(.contentMinSize)
            .defaultSize(width:1020,height:780)
    }
}

struct RefreshKey:Equatable {let input:PreviewRequest?;let retry:Int}

struct Pending: Identifiable {
    let id=UUID()
    let printer:Printer
    let bytes:Data
    let name:String
    let settings:Settings
}

struct Studio:View {
    @State private var file:URL?
    @State private var pages=1
    @State private var settings=Settings()
    @State private var amount="1"
    @State private var advanced=false
    @State private var shifts=[Adjustment:String]()
    @State private var catalog=Catalog()
    @State private var route:LibraryRoute?
    @State private var opened:Entry?
    @State private var book=PrinterBook()
    @State private var configuring=false
    @State private var hasProfiles=false
    #if PREVIEW_CHECK
    let resources=Bundle.main.resourceURL!
    #else
    let resources=Profiles.home
    #endif
    var fileName:String? {opened?.original ?? file?.lastPathComponent}
    var suggestion:Paper {
        guard !proof,let url=file,let (doc,page)=try? loadPage(url,settings.page) else {return settings.paper}
        defer {withExtendedLifetime(doc) {}}
        let (w,h)=shape(page)
        if settings.paper.rotation(w,h) != nil {return settings.paper}
        return Paper.suggested(w,h)
    }
    func show(_ kind:Kind,adding:Bool=false) {
        route=LibraryRoute(kind:kind,adding:adding)
    }
    func choosePaper(_ p:Paper,_ name:String?=nil) {
        settings.use(p,name:name)
    }
    func use(_ entry:Entry) throws {
        switch entry.kind {
        case .stock:return // Legacy entry, absent from library tabs.
        case .paper:choosePaper(entry.settings.paper,entry.name)
        case .preset:apply(entry.settings)
        case .label:
            let count=try catalog.open(entry)
            proof=false;revision=UUID()
            opened=entry;file=catalog.pdf(entry.id);pages=count
            settings=entry.settings;settings.copies=1
            shifts.removeAll();amount="1";advanced=false
        }
    }
    func store(_ entry:Entry,_ old:UUID?) throws {
        try catalog.save(entry,from:file,replacing:old)
        if entry.kind == .label {
            // Always prepare again from the actual library copy.
            try use(entry)
        } else {
            if entry.kind != .preset {try use(entry)}
            note=tr("Zapisano „\(entry.name)” w bibliotece.","Saved “\(entry.name)” to the library.")
        }
    }
    func removeEntry(_ entry:Entry) throws {
        try catalog.remove(entry)
        if opened?.id==entry.id {
            file=nil;opened=nil;settings.page=1;pages=1
        }
    }
    func uses(_ item:Adjustment)->Bool {
        settings.borderless || [.x,.y,.knife].contains(item)
    }
    func value(_ field:Adjustment)->String {
        shifts[field] ?? millimeters(settings[keyPath:field.key])
    }
    @ViewBuilder func adjustment(_ field:Adjustment) -> some View {
        ShiftRow(item:field,text:Binding(get:{value(field)},set:{shifts[field]=$0}))
            .disabled(!uses(field))
    }
    func apply(_ options:Settings) {
        let page=settings.page
        settings=options
        settings.page=page
        amount="1"
        shifts.removeAll()
    }
    var presetMenu:some View {
        Menu {
            let presets=catalog.items(.preset)
            ForEach(presets) {p in
                Button(p.name){apply(p.settings)}
            }
            if !presets.isEmpty {Divider()}
            Button(tr("Zapisz bieżące ustawienia…","Save current settings…")){show(.preset,adding:true)}.disabled(choice==nil)
            Button(tr("Zarządzaj zestawami…","Manage presets…")){show(.preset)}
        } label: { Label(tr("Zestawy","Presets"),systemImage:"slider.horizontal.3") }.fixedSize()
    }
    var selectors:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Menu {
                    ForEach(Paper.standard,id:\.self) {p in Button(p.title){choosePaper(p)}}
                    Divider()
                    ForEach(catalog.items(.paper)) {p in
                        Button(p.name==p.settings.size ? p.name : p.name+" · "+p.settings.size){choosePaper(p.settings.paper,p.name)}
                    }
                    Divider()
                    Button(tr("Zarządzaj formatami…","Manage sizes…")){show(.paper)}
                } label:{Text(settings.paperName.flatMap{$0 != settings.size ? $0+" · "+settings.size : nil} ?? settings.size).lineLimit(1)}
                Button {show(.paper,adding:true)} label:{Image(systemName:"plus")}.help(tr("Dodaj format w mm","Add size in mm"))
            }
            Picker(tr("Profil","Profile"),selection:Binding(get:{settings.media},set:{settings.media=$0;settings.material=nil})) {
                ForEach(Settings.profiles,id:\.self) {n in Text(Settings.stocks[n]!).tag(n)}
            }
        }
    }
    @State private var proof=false
    @State private var revision=UUID()
    @State private var engine=PreviewEngine()
    @State private var rendered:PreparedPreview?
    @State private var previewError:String?
    var request:PreviewRequest? {
        guard hasProfiles,let s=choice else {return nil}
        if proof {return PreviewRequest(.proof,s)}
        guard let file else {return nil}
        return PreviewRequest(.pdf(file,revision),s)
    }
    var ready:ResultJob? {
        guard let rendered,rendered.request==request else {return nil}
        return rendered.job
    }
    @MainActor func refresh(_ input:PreviewRequest?) async {
        previewError=nil;note=""
        guard let input else {rendered=nil;return}
        if rendered?.request==input {return}
        if rendered?.request.source != input.source {rendered=nil}
        do {
            let result=try await engine.prepare(input,resources)
            guard !Task.isCancelled,input==request else {return}
            rendered=result
        } catch {
            guard !Task.isCancelled,input==request else {return}
            rendered=nil;previewError=error.localizedDescription
        }
    }
    @State private var busy=false
    @State private var note=""
    @State private var retry=0
    @State private var pending:Pending?
    @State private var state:PrinterState = .checking
    @State private var problem:String?
    var choice:Settings? {
        guard let n=Int(proof ? "1" : amount),(1...999).contains(n) else {return nil}
        var s=settings
        s.copies=n
        for item in Adjustment.allCases {
            if !uses(item) {s[keyPath:item.key]=0;continue}
            guard let v=parseMM(value(item),item) else {return nil}
            s[keyPath:item.key]=v
        }
        return s.valid ? s : nil
    }
    var invalidReason:String {
        for item in Adjustment.allCases where uses(item) && parseMM(value(item),item)==nil {
            return tr("\(item.name) • wpisz do ±\(millimeters(item.limit)) mm, maks. 2 miejsca po przecinku.","\(item.name) • enter up to ±\(millimeters(item.limit)) mm, with up to 2 decimal places.")
        }
        return tr("Wybierz prawidłowy tryb cięcia i od 1 do 999 kopii.","Select a valid cutting mode and 1–999 copies.")
    }
    func summary(_ s:Settings) -> String {
        let edges=s.borderless ? "Borderless" : tr("Z marginesami","With margins")
        var lines=["\(s.size)   •   \(s.stockTitle)   •   6 IPS",
                   "\(s.cutting.rawValue)   •   \(edges)",
                   tr("X \(millimeters(s.x))   Y \(millimeters(s.y))   Nóż \(millimeters(s.knife)) mm","X \(millimeters(s.x))   Y \(millimeters(s.y))   Cutter \(millimeters(s.knife)) mm")]
        if s.borderless && (s.top != 0 || s.bottom != 0 || s.left != 0) {
            lines.append(tr("Góra \(millimeters(s.top))   Dół \(millimeters(s.bottom))   Lewa \(millimeters(s.left)) mm","Top \(millimeters(s.top))   Bottom \(millimeters(s.bottom))   Left \(millimeters(s.left)) mm"))
        }
        return lines.joined(separator:"\n")
    }
    func select(_ url:URL, page:Int=1) {
        do {
            let (doc,p)=try loadPage(url,page)
            let (a,b)=shape(p)
            opened=nil;proof=false;revision=UUID()
            let candidates=[settings.paper]+catalog.papers
            if let match=candidates.first(where:{$0.rotation(a,b) != nil}) {
                if match != settings.paper {
                    choosePaper(match,catalog.items(.paper).first(where:{$0.settings.paper==match})?.name)
                }
            } else {
                let proposed=Paper.suggested(a,b)
                if proposed.valid {choosePaper(proposed)}
                else {show(.paper,adding:true)}
            }
            pages=doc.numberOfPages
            settings.page=page
            amount="1";file=url
        } catch { problem=error.localizedDescription }
    }
    func pick() {
        let picker=NSOpenPanel()
        picker.allowedContentTypes=[.pdf]
        if picker.runModal() == .OK, let url=picker.url { select(url) }
    }
    func save() {
        guard let job=ready,let s=request?.settings else{return}
        let picker=NSSavePanel()
        let title=proof ? "L801-Test" : ((fileName ?? "PDF") as NSString).deletingPathExtension
        picker.nameFieldStringValue=title+"-p\(s.page)-x\(s.copies).prn"
        if picker.runModal() == .OK,let dest=picker.url {
            do {
                guard dest.pathExtension.lowercased()=="prn" else {throw Failure(tr("Zapisz z rozszerzeniem .prn","Use the .prn file extension."))}
                try job.data.write(to:dest,options:.atomic);note=tr("Zapisano \(dest.lastPathComponent). Nic nie wysłano.","Saved \(dest.lastPathComponent). Nothing was sent.")
            } catch {problem=error.localizedDescription}
        }
    }
    func send(_ job:Pending) {
        busy=true;note=tr("Sprawdzanie drukarki…","Checking printer…")
        Task { @MainActor in
            defer {busy=false}
            do {
                guard job.printer==book.active else {throw Failure(tr("Wybierz drukarkę ponownie.","Reselect the printer."))}
                let current=try await printerState(job.printer)
                state=current
                guard current == .ready else {
                    note=tr("Nic nie wysłano. Poczekaj na gotowość drukarki.","Nothing sent. Wait for the printer to be ready.")
                    problem="L801 • " + current.title + ". " + note
                    return
                }
                note=tr("Wysyłanie do L801…","Sending to L801…")
                try await Task.detached {try writeJob(job.bytes,to:job.printer)}.value
                note=tr("Dane wysłane. Sprawdź wydruk na urządzeniu.","Data sent. Check the printed label.")
            } catch { state = .unavailable;note=tr("Sprawdź drukarkę przed ponowieniem.","Check the printer before retrying.");problem=error.localizedDescription }
        }
    }
    func status() async {
        guard let device=book.active else {state = .unpaired;return}
        state = .checking
        let result=try? await printerState(device)
        guard !Task.isCancelled,device==book.active else {return}
        state=result ?? .unavailable
    }
    var general:some View {
        VStack(alignment:.leading,spacing:15) {
            Text(tr("Format etykiety","Label size")).font(.headline)
            selectors
            Toggle(tr("Bez marginesów (Borderless)","Borderless"),isOn:$settings.borderless)
            Divider()
            Text(tr("Obraz","Image")).font(.headline)
            Toggle(tr("Obróć o 180°","Rotate 180°"),isOn:$settings.flip)
            Toggle(tr("Odbicie lustrzane","Mirror"),isOn:$settings.mirror)
            Toggle(tr("Skala szarości","Grayscale"),isOn:$settings.grayscale)
        }
    }
    var media:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(tr("Cięcie","Page cutting")).font(.headline)
            Picker(tr("Cięcie","Page cutting"),selection:$settings.cutting) {
                ForEach(CutMode.allCases,id:\.self) {m in Text(m.rawValue).tag(m)}
            }.labelsHidden().pickerStyle(.segmented).disabled(!settings.canPresent)
                .help(settings.canPresent ? "" : tr("Print and Present do 203,2 mm","Print and Present up to 203.2 mm"))
            Divider()
            HStack {
                Text(tr("Położenie (mm)","Position (mm)")).font(.headline)
                Spacer()
                Button(tr("Wyzeruj wszystko","Reset all to zero")) {
                    for field in Adjustment.allCases {shifts[field]=millimeters(0)}
                }.buttonStyle(.link)
            }
            adjustment(.x)
            adjustment(.y)
            Divider()
            Text(tr("Korekta nośnika (mm)","Media offsets (mm)")).font(.headline)
            adjustment(.top)
            adjustment(.bottom)
            adjustment(.left)
            adjustment(.knife)
        }
    }
    var setup:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Button(tr("Otwórz PDF…","Open PDF…"),action:pick).keyboardShortcut("o")
                Button {show(.label,adding:true)} label:{Label(tr("Zapisz etykietę…","Save label…"),systemImage:"tag")}
                    .disabled(proof || file==nil || choice==nil)
                Spacer()
            }
            if proof {
                Label(tr("Wydruk próbny · 1 szt.","Test print · 1 copy"),systemImage:"printer").foregroundStyle(.secondary)
            } else if let fileName {
                Text(opened.map{$0.name+" · "+fileName} ?? fileName)
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                HStack {
                    Stepper(tr("Strona  \(settings.page) z \(pages)","Page  \(settings.page) of \(pages)"),value:$settings.page,in:1...max(pages,1)).disabled(pages==1).fixedSize()
                    Spacer()
                    Text(tr("Kopie","Copies"))
                    TextField("1–999",text:$amount).frame(width:60).textFieldStyle(.roundedBorder).multilineTextAlignment(.trailing)
                }
            }
            Picker(tr("Ustawienia","Settings"),selection:$advanced) {
                Text(tr("Ogólne","General")).tag(false)
                Text("Media").tag(true)
            }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
            if advanced {media} else {general}
            Spacer(minLength:0)
            if choice==nil {
                Text(invalidReason).foregroundStyle(.red).font(.caption).fixedSize(horizontal:false,vertical:true)
            }
            Button {proof.toggle()} label:{
                Label(proof ? (file==nil ? tr("Zamknij próbę","Close test") : tr("Wróć do PDF","Back to PDF")) : tr("Wydruk próbny","Test print"),
                      systemImage:proof ? "arrow.uturn.backward" : "printer").frame(maxWidth:.infinity)
            }.controlSize(.large)
        }.padding(20).frame(width:366)
    }
    func pagePreview(_ result:PreparedPreview) -> some View {
        let s=result.request.settings
        let image=result.job.preview
        let w=(s.mm*800/25.4).rounded(),h=(s.length*800/25.4).rounded()
        return Color.white.aspectRatio(w/h,contentMode:.fit)
            .overlay {
                GeometryReader { proxy in
                    let scale=proxy.size.width/w
                    let inset=s.cropInset*scale
                    let frameW=Double(image.width)*scale,frameH=Double(image.height)*scale
                    let dx=(s.x*800/25.4).rounded()*scale,dy=(s.y*800/25.4).rounded()*scale
                    ZStack(alignment:.topLeading) {
                        if !s.borderless {Color(white:0.87)}
                        Image(decorative:image,scale:1).resizable()
                            .frame(width:frameW,height:frameH)
                            .offset(x:dx,y:dy)
                            .background(.white).clipped()
                            .offset(x:inset,y:inset)
                    }
                }
            }.clipped()
            .help(tr("Orientacyjne położenie X i Y, bez korekt mechanicznych","Approximate X and Y position before printer adjustments"))
    }
    var preview:some View {
        VStack(spacing:12) {
            ZStack {
                Color(nsColor:.underPageBackgroundColor)
                if !hasProfiles {
                    Button(tr("Skonfiguruj profile…","Set up profiles…")){configuring=true}
                } else if let previewError {
                    VStack(spacing:12) {
                        Image(systemName:"exclamationmark.triangle").font(.title2).foregroundStyle(.orange)
                        Text(previewError).multilineTextAlignment(.center)
                        Button(tr("Ponów","Retry")){revision=UUID(); retry+=1}
                    }.padding(28)
                } else if request != nil {
                    if let rendered,rendered.request.source==request?.source {
                        pagePreview(rendered)
                            .shadow(color:.black.opacity(0.13),radius:6,y:3).padding(20)
                            .opacity(ready==nil ? 0.45 : 1)
                    }
                    if ready==nil {ProgressView().controlSize(.small).padding(10).background(.regularMaterial,in:Circle())}
                } else {
                    Button(action:pick) {
                        Image(systemName:"doc.badge.plus").font(.system(size:44))
                    }.buttonStyle(.plain).foregroundStyle(.secondary).help(tr("Otwórz PDF…","Open PDF…"))
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).clipShape(RoundedRectangle(cornerRadius:12))
            if !note.isEmpty {
                Text(note).lineLimit(2).font(.callout).multilineTextAlignment(.center).textSelection(.enabled)
            }
            HStack {
                Button(tr("Zapisz PRN…","Save PRN…"),action:save)
                Spacer()
                if let s=request?.settings {
                    Text("\(s.size)  ·  \(s.copies) \(tr("szt.",s.copies==1 ? "copy" : "copies"))").font(.callout).foregroundStyle(.secondary)
                }
                Button(book.active==nil ? tr("Dodaj drukarkę…","Add printer…") : (proof ? tr("Drukuj próbę…","Print test…") : tr("Drukuj…","Print…"))) {
                    guard let target=book.active else {configuring=true;return}
                    if let s=request?.settings,let j=ready {
                        let name=proof ? tr("Wydruk próbny","Test print") : "\(opened?.name ?? fileName ?? "PDF") · \(tr("strona","page")) \(s.page)"
                        pending=Pending(printer:target,bytes:j.data,name:name,settings:s)
                    }
                }.buttonStyle(.borderedProminent)
            }.controlSize(.large).disabled(ready==nil)
        }.padding([.vertical,.trailing],22)
    }
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                Button {configuring=true} label:{
                    Label(book.active?.name ?? tr("Dodaj drukarkę…","Add printer…"),systemImage:"printer.fill")
                        .lineLimit(1).font(.headline).foregroundStyle(.teal)
                }.buttonStyle(.plain).help(book.active?.ip ?? tr("Drukarki","Printers"))
                Text("0.7").font(.caption.bold()).foregroundStyle(.teal)
                if book.active != nil {
                    Circle().fill(state == .ready ? Color.green : Color.secondary).frame(width:8,height:8)
                    Text(state.title).font(.callout)
                    Button {Task {await status()}} label:{Image(systemName:"arrow.clockwise")}.buttonStyle(.plain)
                }
                Spacer()
                LanguageMenu()
                Button {configuring=true} label:{Image(systemName:"gearshape")}.help(tr("Konfiguracja","Setup"))
                Button {show(.label)} label:{Label(tr("Biblioteka","Library"),systemImage:"books.vertical.fill")}
                    .buttonStyle(.borderedProminent).tint(.teal).keyboardShortcut("l")
                presetMenu
            }.padding(.horizontal,22).padding(.vertical,14)
            Divider()
            HStack(spacing:0) { setup;preview }
        }
        .frame(minWidth:935,minHeight:720)
        .disabled(busy)
        .task {
            do {
                #if PREVIEW_CHECK
                catalog=Catalog(root:FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
                try catalog.load()
                hasProfiles=true
                #else
                try catalog.load(legacy:UserDefaults.standard.data(forKey:"L801.savedPresets.v1"))
                #endif
            } catch {problem=tr("Nie można wczytać biblioteki. ","Unable to load the library. ")+error.localizedDescription}
            #if PREVIEW_CHECK
            await checkPreview()
            #else
            hasProfiles=Profiles.complete(resources)
            do {
                book=try PrinterBook.load()
                settings.x=book.active?.startX ?? 0
                settings.knife=book.active?.startKnife ?? 0
                configuring=book.active==nil || !hasProfiles
            } catch {problem=error.localizedDescription}
            #endif
        }
        .task(id:RefreshKey(input:request,retry:retry)) { [request] in await refresh(request) }
        .task(id:book.active) {await status()}
        .sheet(isPresented:$configuring,onDismiss:{
            revision=UUID()
            Task {await status()}
        }) {PrinterSetup(book:$book,hasProfiles:$hasProfiles,profilesURL:resources)}
        .onChange(of:Language.shared.code) {_,_ in
            note=""
            if previewError != nil {retry+=1}
        }
        .sheet(item:$route) {r in
            LibraryPanel(catalog:$catalog,choice:choice,fileName:proof ? nil : fileName,savedName:opened?.name,suggested:suggestion,
                         use:use,save:store,remove:removeEntry,kind:r.kind,adding:r.adding)
        }
        .confirmationDialog(tr("Potwierdź wydruk","Confirm print"),isPresented:Binding(get:{pending != nil},set:{if !$0 { pending=nil }}),titleVisibility:.visible,presenting:pending) { job in
            Button(tr("Wyślij na L801 (\(job.settings.copies) szt.)","Print × \(job.settings.copies)"), role:.destructive) {send(job)}
            Button(tr("Anuluj","Cancel"),role:.cancel){}
        } message: {job in
            let s=job.settings
            Text("\(job.printer.name) · \(job.printer.ip)\n\(job.name)\n\(summary(s))")
        }
        .alert("L801",isPresented:Binding(get:{problem != nil},set:{if !$0 {problem=nil}})) {Button("OK",role:.cancel){}} message:{Text(problem ?? "")}
    }
}

#if PREVIEW_CHECK
extension Studio {
    @MainActor func checkPreview() async {
        func pause(_ ms:UInt64) async {try? await Task.sleep(nanoseconds:ms*1_000_000)}
        func waitReady() async {
            for _ in 0..<100 {
                if ready != nil {return}
                await pause(80)
            }
            fatalError(previewError ?? "No preview")
        }
        let root=FileManager.default.currentDirectoryPath
        func snapshot(_ name:String) {
            let win=NSApp.windows.first(where:{$0.title.contains("L801")})!
            var active=win
            while let next=active.attachedSheet {active=next}
            let v=active.contentView!
            let rep=v.bitmapImageRepForCachingDisplay(in:v.bounds)!
            v.cacheDisplay(in:v.bounds,to:rep)
            try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:root+"/tmp/ui/"+name+".png"))
        }
        await pause(500)
        precondition(request==nil && ready==nil)
        snapshot("empty")
        hasProfiles=false
        configuring=true
        await pause(500)
        snapshot("setup")
        configuring=false;hasProfiles=true
        await pause(400)
        proof=true
        await waitReady()
        snapshot("proof")
        proof=false
        select(URL(fileURLWithPath:root+"/tmp/ui/fixture.pdf"),page:2)
        await waitReady()
        let first=ready!.data
        settings.use(.large)
        await pause(900)
        precondition(ready==nil && previewError != nil)
        settings.use(.small)
        await waitReady()
        precondition(first==ready!.data)
        for n in 1...8 {
            amount=String(n+1)
            precondition(ready==nil)
            await pause(80)
            precondition(ready==nil)
        }
        await waitReady()
        precondition(first != ready!.data && request?.settings.copies==9)
        amount="";await pause(100)
        precondition(ready==nil && request==nil)
        amount="22"
        advanced=true
        shifts[.x]="1,20";settings.grayscale=true
        await waitReady()
        snapshot("media")
        proof=true
        await waitReady()
        precondition(request?.settings.copies==1 && request?.settings.page==1)
        proof=false
        await waitReady()
        precondition(settings.page==2 && request?.settings.copies==22)
        settings.grayscale=false;advanced=false
        settings.borderless=false;shifts[.x]="0"
        await waitReady()
        snapshot("margins")
        show(.label)
        await pause(600)
        snapshot("library")
        route=nil
        await pause(500)
        show(.preset)
        await pause(600)
        snapshot("presets")
        await pause(1200)
        snapshot("edit-preset")
        print("UI: debounce, empty input, refresh, proof, library and project restoration OK")
        exit(0)
    }
}
#endif
