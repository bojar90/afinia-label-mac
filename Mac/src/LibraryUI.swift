import SwiftUI
import PDFKit

struct LibraryRoute:Identifiable {
    var id=UUID()
    var kind:Kind
    var adding:Bool
}

struct LibraryPanel:View {
    @Binding var catalog:Catalog
    let choice:Settings?
    let fileName:String?
    let savedName:String?
    let suggested:Paper
    let use:(Entry)throws -> Void
    let save:(Entry,UUID?)throws -> Void
    let remove:(Entry)throws -> Void
    @State var kind:Kind
    @State var adding:Bool
    @State private var search=""
    @State private var deleting:Entry?
    @State private var editing:PresetEdit?
    @State private var error:String?
    @Environment(\.dismiss) private var dismiss
    private func arrows(_ item:Entry)->some View {
        let list=catalog.items(.preset)
        return VStack(spacing:6) {
            ForEach([-1,1],id:\.self) {step in
                Button {
                    do {try catalog.movePreset(item.id,by:step)} catch {self.error=error.localizedDescription}
                } label:{Image(systemName:step<0 ? "chevron.up" : "chevron.down").frame(width:22,height:16)}
                .buttonStyle(.borderless)
                .help(step<0 ? tr("Przesuń wyżej","Move up") : tr("Przesuń niżej","Move down"))
                .disabled(!search.isEmpty || (step<0 ? list.first?.id : list.last?.id)==item.id)
            }
        }
    }
    var filtered:[Entry] {catalog.items(kind).filter{$0.matches(search)}}
    var canAdd:Bool {
        switch kind {
        case .label:return choice != nil && fileName != nil
        case .preset:return choice != nil
        default:return true
        }
    }
    var body:some View {
        Group {
            if adding {
                EntryEditor(catalog:catalog,kind:kind,choice:choice ?? Settings(),fileName:fileName,savedName:savedName,suggested:suggested,
                    cancel:{dismiss()},commit:{item,old in
                        do {try save(item,old);dismiss()} catch {self.error=error.localizedDescription}
                    })
            } else {
                VStack(alignment:.leading,spacing:16) {
                    HStack {
                        Text(tr("Biblioteka","Library")).font(.title.bold())
                        Spacer()
                        Button {adding=true} label:{Label(kind.action+"…",systemImage:"plus")}
                            .disabled(!canAdd).buttonStyle(.borderedProminent)
                    }
                    Picker(tr("Kategoria","Category"),selection:$kind) {
                        ForEach(Kind.tabs) {k in Text(k.title+" (\(catalog.items(k).count))").tag(k)}
                    }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
                    HStack {
                        Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                        TextField(tr("Szukaj","Search"),text:$search).textFieldStyle(.plain)
                        if !search.isEmpty {
                            Button {search=""} label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain)
                        }
                    }.padding(9).background(.quaternary.opacity(0.55),in:RoundedRectangle(cornerRadius:9))
                    if filtered.isEmpty {
                        VStack(spacing:12) {
                            Image(systemName:search.isEmpty ? kind.icon : "magnifyingglass").font(.largeTitle).foregroundStyle(.teal)
                            Text(search.isEmpty ? tr("Brak zapisanych pozycji","No saved items") : tr("Brak wyników","No results")).font(.headline)
                        }.frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else {
                        ScrollView {
                            LazyVStack(spacing:0) {
                                ForEach(filtered) { item in
                                    HStack(spacing:14) {
                                        if kind == .label {
                                            PDFThumbnail(url:catalog.pdf(item.id),page:item.settings.page)
                                        } else if kind == .preset {
                                            arrows(item)
                                        } else {
                                            Image(systemName:kind.icon).font(.title2).foregroundStyle(.teal).frame(width:44)
                                        }
                                        VStack(alignment:.leading,spacing:4) {
                                            Text(item.name).font(.headline).lineLimit(1).help(item.name)
                                            Text(item.detail).foregroundStyle(.secondary).font(.callout).lineLimit(2)
                                            if kind == .label {
                                                Text(item.source).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                            }
                                        }.frame(maxWidth:.infinity,alignment:.leading)
                                        Button(kind == .label ? tr("Otwórz","Open") : tr("Zastosuj","Apply")) {
                                            do {try use(item);dismiss()} catch {self.error=error.localizedDescription}
                                        }
                                        if kind == .preset {
                                            Button(tr("Edytuj","Edit")){editing=PresetEdit(entry:item,copy:false)}
                                            Button {editing=PresetEdit(entry:item,copy:true)} label:{Image(systemName:"doc.on.doc")}
                                                .buttonStyle(.borderless).help(tr("Utwórz kopię","Duplicate"))
                                        }
                                        Button {deleting=item} label:{Image(systemName:"trash")}.buttonStyle(.borderless).help(tr("Usuń z biblioteki","Remove from library"))
                                    }.padding(.vertical,12).padding(.horizontal,6)
                                    Divider()
                                }
                            }
                        }
                    }
                    HStack {
                        Spacer()
                        Button(tr("Zamknij","Close")){dismiss()}.keyboardShortcut(.cancelAction)
                    }
                }.padding(24).frame(width:740,height:540)
                .onChange(of:kind) {_,_ in search=""}
            }
        }
        #if PREVIEW_CHECK
        .task {
            if kind == .preset, let entry=catalog.items(.preset).first {
                try? await Task.sleep(nanoseconds:950_000_000)
                editing=PresetEdit(entry:entry,copy:false)
            }
        }
        #endif
        .sheet(item:$editing) {edit in PresetEditor(catalog:$catalog,edit:edit)}
        .confirmationDialog(tr("Usunąć z biblioteki?","Remove from library?"),isPresented:Binding(get:{deleting != nil},set:{if !$0 {deleting=nil}}),titleVisibility:.visible,presenting:deleting) {item in
            Button(tr("Usuń „\(item.name)”","Remove “\(item.name)”"),role:.destructive) {
                do {try remove(item)} catch {self.error=error.localizedDescription}
            }
            Button(tr("Anuluj","Cancel"),role:.cancel){}
        } message:{item in Text(item.kind == .label ? tr("Kopia w bibliotece trafi do Kosza. Oryginalny plik pozostanie na miejscu.","The library copy will move to the Trash. The original file will stay in place.") : tr("Pozostałe wpisy zachowają swoje ustawienia.","Other items will keep their settings."))}
        .alert(tr("Biblioteka","Library"),isPresented:Binding(get:{error != nil},set:{if !$0 {error=nil}})) {Button("OK"){error=nil}} message:{Text(error ?? "")}
    }
}

struct PDFThumbnail:View {
    let url:URL
    let page:Int
    @State private var image:NSImage?
    var body:some View {
        ZStack {
            RoundedRectangle(cornerRadius:6).fill(.quaternary)
            if let image {Image(nsImage:image).resizable().scaledToFit().padding(4)}
            else {Image(systemName:"doc").foregroundStyle(.secondary)}
        }.frame(width:60,height:72)
        .task(id:url) {
            if let doc=PDFDocument(url:url),let p=doc.page(at:page-1) {
                defer {withExtendedLifetime(doc) {}}
                image=p.thumbnail(of:NSSize(width:112,height:136),for:.cropBox)
            }
        }
    }
}

struct EntryEditor:View {
    let catalog:Catalog
    let kind:Kind
    let choice:Settings
    let fileName:String?
    let savedName:String?
    let suggested:Paper
    let cancel:()->Void
    let commit:(Entry,UUID?)->Void
    @State private var name=""
    @State private var width=""
    @State private var length=""
    @State private var replace=false
    var paper:Paper {Paper(width:Paper.parse(width) ?? 0,length:Paper.parse(length) ?? 0)}
    var trimmed:String {name.trimmingCharacters(in:.whitespacesAndNewlines)}
    var title:String {kind == .paper && trimmed.isEmpty ? paper.title : trimmed}
    var old:Entry? {catalog.existing(kind,title)}
    var problem:String? {
        if kind == .paper {
            if !paper.valid {return tr("Szerokość 50,8–215,9 mm, długość 25,4–1016 mm. Maks. dwa miejsca po przecinku.","Width 50.8–215.9 mm, length 25.4–1016 mm. Up to two decimal places.")}
            if catalog.papers.contains(paper) {return tr("Ten rozmiar jest już na liście formatów.","This size is already on the list.")}
        }
        if title.count>90 {return tr("Nazwa może mieć maksymalnie 90 znaków.","Use up to 90 characters.")}
        return nil
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Label(kind.action,systemImage:kind.icon).font(.title2.bold())
            TextField(kind == .paper ? tr("Nazwa opcjonalna","Optional name") : tr("Nazwa","Name"),text:$name).textFieldStyle(.roundedBorder).controlSize(.large)
            switch kind {
            case .paper:
                HStack(alignment:.bottom,spacing:12) {
                    VStack(alignment:.leading){Text(tr("Szerokość rolki (mm)","Roll width (mm)"));TextField("100",text:$width)}
                    Button {let tmp=length;length=width;width=tmp} label:{Image(systemName:"arrow.left.arrow.right")}.help(tr("Zamień wymiary","Swap dimensions"))
                    VStack(alignment:.leading){Text(tr("Długość etykiety (mm)","Label length (mm)"));TextField("150",text:$length)}
                }.textFieldStyle(.roundedBorder)
            case .stock:EmptyView()
            case .label,.preset:
                if kind == .label {Text("\(fileName ?? "")  ·  \(tr("str.","p.")) \(choice.page)").lineLimit(2).truncationMode(.middle)}
                Text("\(choice.size)  ·  \(choice.stockTitle)\n\(choice.cutting.rawValue)  ·  \(choice.borderless ? "Borderless" : tr("Marginesy","Margins"))").lineSpacing(4)
            }
            if let problem {Text(problem).foregroundStyle(.orange)}
            else if old != nil {Toggle(tr("Zastąp istniejący wpis o tej nazwie","Replace the existing item with this name"),isOn:$replace)}
            HStack {
                Spacer()
                Button(tr("Anuluj","Cancel"),action:cancel).keyboardShortcut(.cancelAction)
                Button(old == nil ? tr("Zapisz","Save") : tr("Zastąp","Replace")) {
                    var s=Settings()
                    switch kind {
                    case .paper:s.use(paper,name:title)
                    default:s=choice
                    }
                    commit(Entry(kind:kind,name:title,settings:s,original:kind == .label ? fileName : nil),old?.id)
                }.keyboardShortcut(.defaultAction).disabled(title.isEmpty || problem != nil || (old != nil && !replace))
            }
        }.padding(24).frame(width:480).fixedSize(horizontal:false,vertical:true)
        .onAppear {
            width=Paper.format(suggested.width);length=Paper.format(suggested.length)
            if kind == .label,let f=fileName {name=savedName ?? (f as NSString).deletingPathExtension}
        }
        .onChange(of:title) {_,_ in replace=false}
    }
}

private struct PresetEdit: Identifiable {
    let entry:Entry
    let copy:Bool
    var id:UUID {entry.id}
}

private struct PresetEditor:View {
    @Binding var catalog:Catalog
    let edit:PresetEdit
    @Environment(\.dismiss) private var dismiss
    @State private var name:String
    @State private var options:Settings
    @State private var shifts=[Adjustment:String]()
    @State private var error:String?

    init(catalog:Binding<Catalog>,edit:PresetEdit) {
        _catalog=catalog
        self.edit=edit
        _options=State(initialValue:edit.entry.settings)
        _name=State(initialValue:edit.entry.name+(edit.copy ? tr(" – kopia"," – copy") : ""))
    }
    private var title:String {name.trimmingCharacters(in:.whitespacesAndNewlines)}
    private var duplicate:Bool {
        guard let match=catalog.existing(.preset,title) else {return false}
        return edit.copy || match.id != edit.id
    }
    private var values:Settings? {
        var s=options
        for item in Adjustment.allCases {
            if let text=shifts[item] {
                guard let n=parseMM(text,item) else {return nil}
                s[keyPath:item.key]=n
            }
        }
        return s.valid ? s : nil
    }
    private func field(_ item:Adjustment)->some View {
        ShiftRow(item:item,text:Binding(get:{shifts[item] ?? millimeters(options[keyPath:item.key])},
                                      set:{shifts[item]=$0}))
            .disabled(!options.borderless && [.top,.bottom,.left].contains(item))
    }
    private var format:some View {
        let papers=catalog.papers
        return Picker(tr("Format","Size"),selection:Binding(get:{options.paper},set:{paper in
            options.use(paper,name:catalog.items(.paper).first(where:{$0.settings.paper==paper})?.name)
        })) {
            ForEach(papers,id:\.self) {p in Text(p.title).tag(p)}
            if !papers.contains(options.paper) {Text(options.size).tag(options.paper)}
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            Text(edit.copy ? tr("Kopia zestawu","Duplicate preset") : tr("Edytuj zestaw","Edit preset")).font(.title2.bold())
            TextField(tr("Nazwa","Name"),text:$name).textFieldStyle(.roundedBorder).controlSize(.large)
            HStack(spacing:24) {
                format.frame(maxWidth:.infinity,alignment:.leading)
                Picker(tr("Profil","Profile"),selection:$options.media) {
                    ForEach(Settings.profiles,id:\.self) {n in Text(Settings.stocks[n]!).tag(n)}
                }.onChange(of:options.media) {_,_ in options.material=nil}
            }
            HStack(spacing:24) {
                Picker(tr("Cięcie","Page cutting"),selection:$options.cutting) {
                    ForEach(CutMode.allCases,id:\.self) {mode in Text(mode.rawValue).tag(mode)}
                }.pickerStyle(.segmented).disabled(!options.canPresent)
                Toggle(tr("Bez marginesów","Borderless"),isOn:$options.borderless)
            }
            HStack(spacing:24) {
                Toggle(tr("Obróć o 180°","Rotate 180°"),isOn:$options.flip)
                Toggle(tr("Odbicie lustrzane","Mirror"),isOn:$options.mirror)
                Toggle(tr("Skala szarości","Grayscale"),isOn:$options.grayscale)
            }
            Divider()
            HStack(alignment:.top,spacing:30) {
                VStack(alignment:.leading,spacing:10) {
                    Text(tr("Położenie (mm)","Position (mm)")).font(.headline)
                    field(.x);field(.y)
                }
                VStack(alignment:.leading,spacing:10) {
                    Text(tr("Korekta nośnika (mm)","Media offsets (mm)")).font(.headline)
                    field(.top);field(.bottom);field(.left);field(.knife)
                }
            }
            HStack {
                if duplicate {Text(tr("Ta nazwa jest już zajęta.","This name is already in use.")).foregroundStyle(.red)}
                else if title.count>90 {Text(tr("Maksymalnie 90 znaków.","Up to 90 characters.")).foregroundStyle(.red)}
                else if values==nil {Text(tr("Sprawdź przesunięcia.","Check the offsets.")).foregroundStyle(.red)}
                Spacer()
                Button(tr("Anuluj","Cancel")){dismiss()}.keyboardShortcut(.cancelAction)
                Button(edit.copy ? tr("Zapisz kopię","Save copy") : tr("Zapisz","Save")) {
                    guard let values else {return}
                    do {
                        try catalog.editPreset(edit.id,name:title,settings:values,copy:edit.copy)
                        dismiss()
                    } catch {self.error=error.localizedDescription}
                }.keyboardShortcut(.defaultAction).disabled(duplicate || title.isEmpty || title.count>90 || values==nil)
            }
        }.padding(24).frame(width:680)
        .onChange(of:options.presetTitle) {old,new in
            if name==old {name=new}
        }
        .alert(tr("Zestawy","Presets"),isPresented:Binding(get:{error != nil},set:{if !$0 {error=nil}})) {
            Button("OK"){error=nil}
        } message:{Text(error ?? "")}
    }
}
