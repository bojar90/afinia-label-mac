import Foundation

struct Paper: Codable, Hashable {
    let width: Double
    let length: Double
    static let small=Paper(width:100,length:150)
    static let large=Paper(width:110,length:365)
    static let standard=[small,large]
    var valid: Bool { (50.8...215.9).contains(width) && (25.4...1016).contains(length) }
    var title:String { "\(Self.format(width)) × \(Self.format(length)) mm" }
    static func format(_ n:Double) -> String {
        millimeters(n).replacingOccurrences(of:#"[.,]00$|(?<=[.,][0-9])0$"#,with:"",options:.regularExpression)
    }
    static func parse(_ s:String) -> Double? {
        let v=s.trimmingCharacters(in:.whitespacesAndNewlines).replacingOccurrences(of:",",with:".")
        guard v.range(of:#"^[0-9]{1,4}(?:\.[0-9]{1,2})?$"#,options:.regularExpression) != nil else {return nil}
        return Double(v)
    }
    // Prefer the orientation selected on the roll, including wide and square labels.
    func rotation(_ w:Double,_ h:Double) -> Bool? {
        if abs(w-width)<0.6 && abs(h-length)<0.6 {return false}
        if abs(h-width)<0.6 && abs(w-length)<0.6 {return true}
        return nil
    }
    static func suggested(_ w:Double,_ h:Double) -> Paper {
        func mm(_ x:Double)->Double { (x*100).rounded()/100 }
        let direct=Paper(width:mm(w),length:mm(h))
        let swapped=Paper(width:mm(h),length:mm(w))
        if !direct.valid || (w>h && swapped.valid) {return swapped}
        return direct
    }
}

enum Kind:String, Codable, Identifiable, CaseIterable {
    case label="Etykiety", preset="Zestawy", paper="Formaty", stock="Materiały"
    // Retain .stock for lossless decoding and saving of v0.4 catalogs.
    static let tabs:[Self]=[.label,.preset,.paper]
    var title:String {
        switch self {
        case .label:return tr(rawValue,"Labels")
        case .preset:return tr(rawValue,"Presets")
        case .paper:return tr(rawValue,"Sizes")
        case .stock:return tr(rawValue,"Stock")
        }
    }
    var id:Self {self}
    var action:String {
        switch self {
        case .label:return tr("Zapisz etykietę","Save label")
        case .preset:return tr("Zapisz zestaw","Save preset")
        case .paper:return tr("Dodaj format","Add size")
        case .stock:return tr("Dodaj materiał","Add stock")
        }
    }
    var icon:String {
        switch self {
        case .label:return "tag"
        case .preset:return "slider.horizontal.3"
        case .paper:return "ruler"
        case .stock:return "square.stack.3d.up"
        }
    }
}

extension Settings {
    var presetTitle:String {
        "\(Paper.format(mm)) × \(Paper.format(length))  ·  \(cutting.rawValue)"
    }
}

// Settings are snapshots. A later change of paper, stock or preset cannot
// silently alter an archived label or any other saved item.
struct Entry: Codable, Identifiable {
    var id=UUID()
    let kind:Kind
    var name:String
    var settings:Settings
    var original:String?
    var detail:String {
        let s=settings
        switch kind {
        case .stock:return s.baseName
        case .paper:return s.size
        case .preset,.label:
            var parts=[s.stockTitle,s.borderless ? "Borderless" : tr("Marginesy","Margins")]
            if kind == .preset && name==s.presetTitle {
                parts.append("X "+millimeters(s.x)+" mm")
            } else {
                parts.insert(s.size,at:0)
                parts.insert(s.cutting.rawValue,at:2)
            }
            return parts.joined(separator:"  ·  ")
        }
    }
    var source:String { "\(original ?? "PDF")   ·   \(tr("str.","p.")) \(settings.page)" }
    func matches(_ text:String) -> Bool {
        let q=text.trimmingCharacters(in:.whitespacesAndNewlines)
        return q.isEmpty || [name,detail,settings.size,original ?? "",settings.paperName ?? "",settings.material ?? ""].joined(separator:" ").localizedStandardContains(q)
    }
}

struct Catalog {
    static let home=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("L801 Studio",isDirectory:true)
    let root:URL
    init(root:URL=Self.home) {self.root=root}
    private var index:URL {root.appendingPathComponent("Biblioteka.json")}
    private(set) var entries=[Entry]()
    private var revision:Data?
    private var loaded=false
    func pdf(_ id:UUID) -> URL {root.appendingPathComponent(id.uuidString+".pdf")}
    func items(_ kind:Kind) -> [Entry] {entries.filter{$0.kind==kind}}
    var papers:[Paper] {Paper.standard+items(.paper).map{$0.settings.paper}}
    func existing(_ kind:Kind,_ name:String) -> Entry? {
        entries.first{$0.kind==kind && $0.name.caseInsensitiveCompare(name) == .orderedSame}
    }
    mutating func load(legacy:Data?=nil) throws {
        if FileManager.default.fileExists(atPath:index.path) {
            let raw=try Data(contentsOf:index)
            let list=try JSONDecoder().decode([Entry].self,from:raw)
            guard Set(list.map(\.id)).count==list.count, list.allSatisfy({$0.settings.valid}) else {
                throw Failure(tr("Błąd danych biblioteki. Zachowano pliki na dysku.","Invalid library data. Files on disk are unchanged."))
            }
            entries=list
            revision=raw
            loaded=true
        } else {
            var list=[Entry]()
            if let raw=legacy,!raw.isEmpty {
                let old=try JSONDecoder().decode([Preset].self,from:raw)
                list=old.map{Entry(id:$0.id,kind:.preset,name:$0.name,settings:$0.settings)}
            }
            loaded=true
            entries=list
            if !list.isEmpty {try persist(list)}
        }
        try importMenuPresets()
    }
    // Keep Biblioteka.json readable by 0.4/0.5. The migration marker survives
    // deleting the last preset, including when the catalog contains only PDFs.
    private var presetMigration:URL {root.appendingPathComponent("Zestawy-v1.done")}

    private mutating func importMenuPresets() throws {
        guard !FileManager.default.fileExists(atPath:presetMigration.path) else {return}
        var list=entries
        for (paper,mode) in [(Paper.small,CutMode.roll),(.small,.present),(.large,.roll)] {
            var s=Settings()
            s.use(paper)
            s.cutting=mode
            let name=s.presetTitle
            if existing(.preset,name)==nil {list.append(Entry(kind:.preset,name:name,settings:s))}
        }
        if list.count != entries.count {try persist(list)}
        try Data("1\n".utf8).write(to:presetMigration,options:.atomic)
    }

    mutating func editPreset(_ id:UUID,name:String,settings:Settings,copy:Bool=false) throws {
        let title=name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let i=entries.firstIndex(where:{$0.kind == .preset && $0.id==id}),
              !title.isEmpty,title.count<=90 else {throw Failure(tr("Sprawdź nazwę zestawu.","Check the preset name."))}
        if let match=existing(.preset,title),copy || match.id != id {
            throw Failure(tr("Zestaw o tej nazwie już istnieje.","A preset with this name already exists."))
        }
        var values=settings
        values.page=1;values.copies=1
        guard values.valid else {throw Failure(tr("Sprawdź ustawienia zestawu.","Check the preset settings."))}
        var list=entries
        let changed=Entry(id:copy ? UUID() : id,kind:.preset,name:title,settings:values)
        if copy {list.insert(changed,at:i+1)} else {list[i]=changed}
        try persist(list)
    }

    mutating func movePreset(_ id:UUID,by step:Int) throws {
        let indices=entries.indices.filter{entries[$0].kind == .preset}
        guard step == 1 || step == -1,let i=indices.firstIndex(where:{entries[$0].id==id}),
              indices.indices.contains(i+step) else {return}
        var list=entries
        list.swapAt(indices[i],indices[i+step])
        try persist(list)
    }

    private mutating func persist(_ list:[Entry]) throws {
        guard loaded else {throw Failure(tr("Biblioteka nie została wczytana. Zapis zablokowany, aby chronić dane.","Library unavailable. Saving disabled to protect existing data."))}
        let fm=FileManager.default
        let actual:Data? = fm.fileExists(atPath:index.path) ? try Data(contentsOf:index) : nil
        guard revision==actual else {throw Failure(tr("Biblioteka zmieniła się na dysku. Uruchom aplikację ponownie.","The library changed on disk. Restart the app."))}
        let raw=try JSONEncoder().encode(list)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        try raw.write(to:index,options:.atomic)
        entries=list
        revision=raw
    }
    mutating func save(_ item:Entry,from url:URL?=nil,replacing:UUID?=nil) throws {
        var entry=item
        entry.name=entry.name.trimmingCharacters(in:.whitespacesAndNewlines)
        entry.settings.copies=1
        if entry.kind != .label {entry.settings.page=1}
        guard entry.settings.valid,!entry.name.isEmpty,entry.name.count<=90,
              existing(entry.kind,entry.name)?.id==replacing,
              !entries.contains(where:{$0.id==entry.id}) else {throw Failure(tr("Sprawdź nazwę i ustawienia.","Check the name and settings."))}
        if entry.kind == .paper {
            guard !papers.contains(entry.settings.paper) else {throw Failure(tr("Ten rozmiar już istnieje. Wybierz go z listy formatów.","This size already exists. Select it from the list."))}
        }
        if entry.kind == .preset, let id=replacing {
            try editPreset(id,name:entry.name,settings:entry.settings)
            return
        }
        let fm=FileManager.default
        let target=pdf(entry.id)
        if entry.kind == .label {
            guard let url else {throw Failure(tr("Najpierw otwórz plik PDF.","Open a PDF first."))}
            try fm.createDirectory(at:root,withIntermediateDirectories:true)
            try fm.copyItem(at:url.resolvingSymlinksInPath(),to:target)
        }
        do {
            if entry.kind == .label { _=try open(entry) }
            try persist([entry]+entries.filter{$0.id != replacing})
        } catch {
            if entry.kind == .label {try? fm.removeItem(at:target)}
            throw error
        }
        if entry.kind == .label, let old=replacing {try? fm.trashItem(at:pdf(old),resultingItemURL:nil)}
    }
    func open(_ item:Entry) throws -> Int {
        let s=item.settings
        let (doc,p)=try loadPage(pdf(item.id),s.page)
        let (w,h)=shape(p)
        guard s.paper.rotation(w,h) != nil else {
            throw Failure(tr("Strona PDF nie pasuje do formatu \(s.size). Wybierz właściwy format lub dodaj nowy.","This PDF page does not match \(s.size). Choose the correct size or add a new one."))
        }
        return doc.numberOfPages
    }
    mutating func remove(_ item:Entry) throws {
        try persist(entries.filter{$0.id != item.id})
        if item.kind == .label {try? FileManager.default.trashItem(at:pdf(item.id),resultingItemURL:nil)}
    }
}
