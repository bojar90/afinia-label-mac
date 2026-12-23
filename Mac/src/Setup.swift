import SwiftUI
import UniformTypeIdentifiers

struct LanguageMenu:View {
    var body:some View {
        @Bindable var language=Language.shared
        Picker(tr("Język","Language"),selection:$language.code) {
            Text("Polski").tag("pl")
            Text("English").tag("en")
        }.labelsHidden().fixedSize()
    }
}

struct PrinterSetup:View {
    @Binding var book:PrinterBook
    @Binding var hasProfiles:Bool
    let profilesURL:URL
    @Environment(\.dismiss) private var dismiss
    @State private var address=""
    @State private var nickname=""
    @State private var verified:Panel?
    @State private var checking=false
    @State private var importing=false
    @State private var removing:Printer?
    @State private var problem:String?
    var ip:String {address.trimmingCharacters(in:.whitespacesAndNewlines)}
    var name:String {nickname.trimmingCharacters(in:.whitespacesAndNewlines)}
    func update(_ change:(inout PrinterBook)throws -> Void) {
        do {
            var next=book
            try change(&next)
            #if !PREVIEW_CHECK
            try next.save()
            #endif
            book=next
            verified=nil;address="";nickname=""
        } catch {problem=error.localizedDescription}
    }
    func check() {
        let host=ip
        checking=true;verified=nil;problem=nil
        Task { @MainActor in
            defer {checking=false}
            do {
                let found=try await inspectPrinter(host)
                guard !Task.isCancelled,host==ip else {return}
                verified=found
                if name.isEmpty {nickname=book.list.first(where:{$0.id==found.id})?.name ?? "Afinia L801"}
            } catch {
                problem=(error as? Failure)?.message ?? tr("Brak odpowiedzi. Sprawdź adres i dostęp do sieci lokalnej.","No response. Check the address and local network access.")
            }
        }
    }
    func importFiles() {
        let open=NSOpenPanel()
        open.canChooseDirectories=true
        open.canChooseFiles=true
        open.allowedContentTypes=[.zip,.folder]
        guard open.runModal() == .OK,let url=open.url else {return}
        let target=profilesURL
        importing=true;problem=nil
        Task { @MainActor in
            defer {importing=false}
            do {
                try await Task.detached(priority:.userInitiated) {try Profiles.install(from:url,to:target)}.value
                hasProfiles=true
            } catch {problem=error.localizedDescription}
        }
    }
    var profiles:some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label(tr("Profile druku","Print profiles"),systemImage:hasProfiles ? "checkmark.circle.fill":"square.stack.3d.up").font(.headline)
                Spacer()
                if importing {ProgressView().controlSize(.small)}
                Button(hasProfiles ? tr("Importuj ponownie…","Reimport…") : tr("Importuj ZIP lub folder…","Import ZIP or folder…"),action:importFiles)
            }
            if !hasProfiles {
                Link(tr("Pobierz pakiet L801 ze strony Afinia ↗","Get the L801 driver package from Afinia ↗"),destination:URL(string:"https://afinialabel.com/product-support/l801-support/")!)
                Text(tr("Wybierz „L801 Driver & Firmware” 16.2.2 i zaimportuj pobrany ZIP. Instalacja w Windows nie jest potrzebna.",
                        "Select “L801 Driver & Firmware” 16.2.2 and import the downloaded ZIP. No Windows installation is needed."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    var devices:some View {
        VStack(alignment:.leading,spacing:10) {
            Text(tr("Drukarki","Printers")).font(.headline)
            if !book.list.isEmpty {
                ScrollView {
                    VStack(spacing:8) {
                        ForEach(book.list) {item in
                            HStack {
                                Image(systemName:book.selected==item.id ? "checkmark.circle.fill" : "printer").foregroundStyle(.teal)
                                VStack(alignment:.leading) {
                                    Text(item.name).fontWeight(.medium).lineLimit(1)
                                    Text(item.ip+"   ·   "+item.id).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if book.selected != item.id {Button(tr("Wybierz","Select")){update{$0.select(item)}}}
                                Button {address=item.ip;nickname=item.name;verified=nil} label:{Image(systemName:"pencil")}.help(tr("Zmień dane","Edit printer"))
                                Button {removing=item} label:{Image(systemName:"trash")}.help(tr("Usuń","Remove"))
                            }
                        }
                    }
                }.frame(height:min(140,CGFloat(book.list.count*46)))
            }
            HStack {
                TextField(tr("Adres IPv4 drukarki","Printer IPv4 address"),text:$address)
                    .onChange(of:address){_,_ in verified=nil;problem=nil}
                Button(tr("Sprawdź","Check"),action:check).disabled(!Printer.validIP(ip))
                if checking {ProgressView().controlSize(.small)}
            }.textFieldStyle(.roundedBorder)
            if let device=verified {
                Label("Afinia L801   ·   "+device.id+"   ·   "+device.state.title,systemImage:"checkmark.circle").foregroundStyle(.teal)
                HStack {
                    TextField(tr("Nazwa drukarki","Printer name"),text:$nickname).textFieldStyle(.roundedBorder)
                    Button(book.list.contains(where:{$0.id==device.id}) ? tr("Zapisz i wybierz","Save and select") : tr("Dodaj i wybierz","Add and select")) {
                        update{try $0.pair(Printer(name:name,ip:ip,id:device.id))}
                    }.buttonStyle(.borderedProminent).disabled(name.isEmpty || name.count>60)
                }
            } else if !ip.isEmpty && !Printer.validIP(ip) {
                Text(tr("Wpisz lokalny adres IPv4.","Enter a local IPv4 address.")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:18) {
            HStack {
                Text("L801 Studio").font(.title2.bold())
                Spacer()
                LanguageMenu()
            }
            Divider()
            profiles
            Divider()
            devices
            if let problem {Text(problem).foregroundStyle(.red).fixedSize(horizontal:false,vertical:true)}
            HStack {
                Spacer()
                Button(book.active != nil && hasProfiles ? tr("Gotowe","Done") : tr("Później","Later")){dismiss()}
                    .keyboardShortcut(.cancelAction)
            }
        }.padding(24).frame(width:530).disabled(checking || importing).interactiveDismissDisabled(checking || importing)
        .confirmationDialog(tr("Usunąć drukarkę?","Remove printer?"),isPresented:Binding(get:{removing != nil},set:{if !$0 {removing=nil}}),titleVisibility:.visible,presenting:removing) {p in
            Button(p.name+" · "+p.ip,role:.destructive){ update{$0.forget(p)} }
            Button(tr("Anuluj","Cancel"),role:.cancel){}
        }
    }
}
