import Foundation
import Observation

@Observable final class Language {
    static let shared=Language()
    private static let key="L801.language"
    static var system:String {Locale.preferredLanguages.first?.hasPrefix("pl")==true ? "pl" : "en"}
    var code:String {
        didSet {
            #if !PREVIEW_CHECK
            UserDefaults.standard.set(code,forKey:Self.key)
            #endif
        }
    }
    private init() {
        #if PREVIEW_CHECK
        code=CommandLine.arguments.contains("--pl") ? "pl" : "en"
        #else
        code=UserDefaults.standard.string(forKey:Self.key) ?? Self.system
        #endif
    }
}

func tr(_ polish:String,_ english:String)->String {
    Language.shared.code=="pl" ? polish : english
}
