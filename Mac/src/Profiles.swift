import Foundation

// Each installation constructs printer-specific headers and lookup
// tables from a local Afinia driver download without executing the installer.
enum Profiles {
    static var home:URL {Catalog.home.appendingPathComponent("Profiles-v1",isDirectory:true)}
    static func complete(_ folder:URL) -> Bool {
        Settings.profiles.allSatisfy {code in
            [100,110].allSatisfy {width in
                let url=folder.appendingPathComponent("\(width)-\(code).hdr")
                let count=(try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0
                return (77000...78000).contains(count)
            }
        }
    }
    static var invalid:Failure {Failure(tr("Nie znaleziono kompletu profili L801. Wybierz ZIP sterownika 16.2.2 lub jego rozpakowany folder.",
                                        "No complete L801 profile set found. Select the 16.2.2 driver ZIP or its extracted folder."))}
    private static func readZIP(_ url:URL,name:String)throws -> Data {
        // Stream only the requested ICM file. Never extract paths from the ZIP.
        let proc=Process(),pipe=Pipe()
        proc.executableURL=URL(fileURLWithPath:"/usr/bin/unzip")
        proc.arguments=["-p",url.path,"*/drvProfiles/"+name]
        proc.standardInput=FileHandle.nullDevice
        proc.standardError=FileHandle.nullDevice
        proc.standardOutput=pipe
        try proc.run()
        var data=Data()
        while let block=try pipe.fileHandleForReading.read(upToCount:65536),!block.isEmpty {
            data.append(block)
            if data.count>4_000_000 {proc.terminate();throw invalid}
        }
        proc.waitUntilExit()
        guard proc.terminationStatus==0 else {throw invalid}
        return data
    }

    private static func tables(_ bytes:Data,_ title:String)throws -> (Data,Data) {
        let substrate=["Premium Matte Coated Label":"Matte Coated Paper","Premium Glossy Label":"Premium Gloss Label"][title] ?? title
        guard bytes.count<4_000_000,let start=bytes.range(of:Data("<?xml".utf8))?.lowerBound,
              let xml=String(data:bytes[start...],encoding:.utf8),
              xml.contains("<substrate value=\"\(substrate)\""),xml.contains("BGR17CMYK"),
              xml.contains("<printMode value=\"best\"") else {throw invalid}
        var tail=xml[...]
        func array(_ tag:String,_ count:Int)throws -> [UInt8] {
            guard let open=tail.range(of:"<"+tag+" "),let body=tail[open.upperBound...].firstIndex(of:">"),
                  let end=tail[body...].range(of:"</"+tag+">") else {throw invalid}
            let tokens=tail[tail.index(after:body)..<end.lowerBound].split(whereSeparator:{$0.isWhitespace})
            guard tokens.count==count else {throw invalid}
            tail=tail[end.upperBound...]
            return try tokens.map {guard let n=UInt8($0) else {throw invalid};return n}
        }
        let lut=try array("lutArray",19652),main=try array("ditherArray",50176),yellow=try array("ditherArray",7168)
        var rgb=Data(),dots=Data()
        for r in 0..<17 {for g in 0..<17 {for b in 0..<17 {
            let at=(b*289+g*17+r)*4
            rgb.append(contentsOf:lut[at..<(at+4)])
        }}}
        for row in 0..<224 {
            dots.append(contentsOf:main[row*224..<(row+1)*224])
            dots.append(contentsOf:yellow[row*32..<(row+1)*32])
        }
        return (rgb,dots)
    }

    static func install(from url:URL,to target:URL)throws {
        let fm=FileManager.default
        let isFolder=try url.resourceValues(forKeys:[.isDirectoryKey]).isDirectory==true
        var sources=[String:URL]()
        if isFolder,let files=fm.enumerator(at:url,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles,.skipsPackageDescendants]) {
            for case let file as URL in files where file.lastPathComponent.hasSuffix(".1600x1600.color.icm") {
                let info=try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
                if info.isRegularFile==true,info.isSymbolicLink != true,(info.fileSize ?? 0)<4_000_000 {
                    sources[file.lastPathComponent]=file
                }
            }
        }
        let staging=target.deletingLastPathComponent().appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:staging,withIntermediateDirectories:true)
        defer {if fm.fileExists(atPath:staging.path) {try? fm.removeItem(at:staging)}}
        for code in Settings.profiles {
            guard let title=Settings.stocks[code] else {throw invalid}
            let filename="AFINIAL801"+title+".1600x1600.color.icm"
            let data:Data
            if isFolder {
                guard let source=sources[filename] else {throw invalid}
                data=try Data(contentsOf:source)
            } else {data=try readZIP(url,name:filename)}
            let (rgb,dots)=try tables(data,title)
            for width in [100,110] {
                let name="\(width)-\(code)"
                let header=L801Protocol.header(media:code,title:title,filename:filename,
                                               large:width==110,rgb:rgb,dots:dots)
                try header.write(to:staging.appendingPathComponent(name+".hdr"))
            }
        }
        guard complete(staging) else {throw invalid}
        if fm.fileExists(atPath:target.path) {
            _=try fm.replaceItemAt(target,withItemAt:staging)
        } else {try fm.moveItem(at:staging,to:target)}
    }
}
