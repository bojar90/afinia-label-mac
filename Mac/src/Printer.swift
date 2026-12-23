import Foundation
import Darwin

struct Printer:Codable,Equatable,Identifiable {
    let name:String
    let ip:String
    let id:String
    var startX:Double?
    var startKnife:Double?

    static func validIP(_ ip:String)->Bool {
        let parts=ip.split(separator:".",omittingEmptySubsequences:false)
        guard parts.count==4 else {return false}
        let bytes=parts.compactMap{UInt8($0)}
        guard bytes.count==4,bytes.map({String($0)}).joined(separator:".")==ip else {return false}
        return bytes[0]==10 || (bytes[0]==172 && (16...31).contains(bytes[1])) ||
            (bytes[0]==192 && bytes[1]==168) || (bytes[0]==169 && bytes[1]==254)
    }
    var valid:Bool {Self.validIP(ip) && !name.isEmpty && name.count<=60 && !id.isEmpty && id.count<=64}
}

// This file belongs to this Mac. A transferred label never selects a printer.
struct PrinterBook:Codable,Equatable {
    private(set) var list=[Printer]()
    private(set) var selected:String?
    var active:Printer? {list.first{$0.id==selected}}
    static var location:URL {FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("L801 Studio/Printers.json")}
    static func load(from url:URL=location)throws -> Self {
        guard FileManager.default.fileExists(atPath:url.path) else {return Self()}
        let book=try JSONDecoder().decode(Self.self,from:Data(contentsOf:url))
        guard book.list.allSatisfy(\.valid),Set(book.list.map(\.id)).count==book.list.count,
              Set(book.list.map(\.ip)).count==book.list.count,
              book.selected==nil || book.active != nil else {throw Failure(tr("Błąd listy drukarek.","Invalid printer list."))}
        return book
    }
    func save(to url:URL=location)throws {
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(self).write(to:url,options:.atomic)
    }
    mutating func pair(_ device:Printer)throws {
        guard device.valid else {throw Failure(tr("Sprawdź dane drukarki.","Check printer details."))}
        guard !list.contains(where:{$0.ip==device.ip && $0.id != device.id}) else {
            throw Failure(tr("Pod tym adresem zapisano inną drukarkę. Sprawdź identyfikator i usuń poprzedni wpis.",
                             "Another printer is saved at this address. Check the ID and remove the old entry first."))
        }
        var updated=device
        if let prior=list.first(where:{$0.id==device.id}) {
            updated.startX=prior.startX;updated.startKnife=prior.startKnife
        }
        list.removeAll{$0.id==device.id}
        list.append(updated)
        selected=device.id
    }
    mutating func select(_ device:Printer) {if list.contains(device) {selected=device.id}}
    mutating func forget(_ device:Printer) {
        list.removeAll{$0.id==device.id}
        if selected==device.id {selected=nil}
    }
}

enum PrinterState:Equatable {
    case unpaired,checking,ready,printing,servicing,other,unavailable
    var title:String {
        switch self {
        case .unpaired:return tr("Dodaj drukarkę…","Add printer…")
        case .checking:return tr("Sprawdzam…","Checking…")
        case .ready:return "Online"
        case .printing:return tr("Drukowanie","Printing")
        case .servicing:return tr("Obsługa głowicy","Servicing printhead")
        case .other:return tr("Sprawdź panel","Check panel")
        case .unavailable:return tr("Brak połączenia","Offline")
        }
    }
    static func read(_ text:String) -> PrinterState {
        if text.contains("Printer status: Printer Online ") || text.hasSuffix("Printer status: Printer Online") {return .ready}
        if text.contains("Printer status: Printing...") {return .printing}
        if text.contains("Printer status: Servicing Printhead...") {return .servicing}
        return .other
    }
}

struct Panel {
    let id:String
    let state:PrinterState
    init(html:String)throws {
        let text=html.replacingOccurrences(of:"<[^>]*>",with:" ",options:.regularExpression)
            .replacingOccurrences(of:"&nbsp;",with:" ").split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
        let marker="Printer Model: Afinia L801 Print engine ID: "
        guard let start=text.range(of:marker),let engine=text[start.upperBound...].split(separator:" ").first,
              engine.range(of:#"^[A-Za-z0-9_-]{3,64}$"#,options:.regularExpression) != nil,
              text.contains("Printer status: ") else {
            throw Failure(tr("Panel nie potwierdził modelu Afinia L801 i identyfikatora.","Could not verify an Afinia L801 and its engine ID."))
        }
        id=String(engine);state=PrinterState.read(text)
    }
    func checked(_ printer:Printer)throws -> PrinterState {
        guard id==printer.id else {
            throw Failure(tr("Pod tym adresem jest inna drukarka. Nic nie wysłano.","Printer ID changed. Nothing was sent."))
        }
        return state
    }
}

private final class LocalPanelDelegate:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {completionHandler(nil)}
}

func inspectPrinter(_ ip:String) async throws -> Panel {
    guard Printer.validIP(ip),let url=URL(string:"http://\(ip)/cfg/home.htm?_main=PRINTERSTATUS&_sub=INFORMATIONMENU&_lang=en") else {
        throw Failure(tr("Podaj lokalny adres IPv4.","Enter a local IPv4 address."))
    }
    let config=URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest=5
    config.timeoutIntervalForResource=8
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    config.connectionProxyDictionary = [:]
    let session=URLSession(configuration:config,delegate:LocalPanelDelegate(),delegateQueue:nil)
    defer {session.invalidateAndCancel()}
    let (page,reply)=try await session.data(from:url)
    guard (reply as? HTTPURLResponse)?.statusCode==200,reply.url?.host==ip,page.count<2_000_000 else {
        throw Failure(tr("Panel drukarki nie odpowiada.","Printer panel unavailable."))
    }
    return try Panel(html:String(decoding:page,as:UTF8.self))
}

func printerState(_ printer:Printer) async throws -> PrinterState {
    try await inspectPrinter(printer.ip).checked(printer)
}

// One TCP job. Never automatically repeat a partial or uncertain transmission.
func writeJob(_ data:Data,to printer:Printer) throws {
    guard printer.valid else {throw Failure(tr("Nieprawidłowa drukarka.","Invalid printer."))}
    let fd=socket(AF_INET,SOCK_STREAM,IPPROTO_TCP)
    guard fd>=0 else {throw Failure(tr("Nie można otworzyć gniazda TCP.","Could not open a TCP socket."))}
    defer {close(fd)}
    var flag:Int32=1, timeout=timeval(tv_sec:20,tv_usec:0)
    guard setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&flag,socklen_t(MemoryLayout<Int32>.size))==0,
          setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,socklen_t(MemoryLayout<timeval>.size))==0
    else {throw Failure(tr("Błąd ustawień połączenia.","Connection setup failed."))}
    var addr=sockaddr_in()
    addr.sin_len=UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family=sa_family_t(AF_INET)
    addr.sin_port=UInt16(9100).bigEndian
    addr.sin_addr.s_addr=inet_addr(printer.ip)
    let ok=withUnsafePointer(to:&addr){ ptr in
        ptr.withMemoryRebound(to:sockaddr.self,capacity:1) {Darwin.connect(fd,$0,socklen_t(MemoryLayout<sockaddr_in>.size))}
    }
    guard ok==0 else {throw Failure(tr("Brak połączenia z portem 9100.","Cannot connect to port 9100."))}
    try data.withUnsafeBytes {buf in
        var sent=0
        while sent<buf.count {
            let n=Darwin.send(fd,buf.baseAddress!.advanced(by:sent),buf.count-sent,0)
            if n<0 && errno==EINTR {continue}
            guard n>0 else {throw Failure(tr("Przerwano po \(sent) B. Sprawdź drukarkę przed ponowieniem.","Interrupted after \(sent) bytes. Check the printer before retrying."))}
            sent+=n
        }
    }
    shutdown(fd,SHUT_WR)
}
