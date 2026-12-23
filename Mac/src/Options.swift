import SwiftUI

enum CutMode: String, Codable, CaseIterable {
    case roll = "Roll to Roll"
    case present = "Print and Present"
}

enum Adjustment: String, CaseIterable, Codable {
    case x, y, top, bottom, left, knife
    var name: String {
        switch self {
        case .x: return tr("Poziomo","Horizontal")
        case .y: return tr("Pionowo","Vertical")
        case .top: return "Top of Form"
        case .bottom: return "Bottom of Form"
        case .left: return "Left Edge"
        case .knife: return tr("Nóż (Cutter)","Cutter")
        }
    }
    var info: String {
        switch self {
        case .x: return tr("Przesunięcie projektu w poprzek rolki.","Move the image across the roll.")
        case .y: return tr("Przesunięcie projektu wzdłuż rolki.","Move the image along the roll.")
        case .top: return tr("Wartość dodatnia przesuwa obraz ku górnej krawędzi.","Positive values move the image towards the top edge.")
        case .bottom: return tr("Wartość dodatnia przycina więcej od dołu.","Positive values crop more from the bottom.")
        case .left: return tr("Wartość dodatnia przesuwa obraz w lewo.","Positive values move the image to the left.")
        case .knife: return tr("Regulacja miejsca odcięcia etykiety.","Adjust the cut position.")
        }
    }
    var limit: Double { self == .x || self == .y ? 10 : 12.7 }
    var key: WritableKeyPath<Settings, Double> {
        switch self {
        case .x: return \.x
        case .y: return \.y
        case .top: return \.top
        case .bottom: return \.bottom
        case .left: return \.left
        case .knife: return \.knife
        }
    }
}

func millimeters(_ x: Double) -> String {
    String(format:"%.2f",x).replacingOccurrences(of:".",with:tr(",","."))
}
func parseMM(_ text:String, _ field:Adjustment) -> Double? {
    let v=text.trimmingCharacters(in:.whitespacesAndNewlines)
        .replacingOccurrences(of:",",with:".").replacingOccurrences(of:"−",with:"-")
    guard v.range(of: #"^[+-]?(?:[0-9]+(?:\.[0-9]{0,2})?|\.[0-9]{1,2})$"#,options:.regularExpression) != nil,
          let n=Double(v), abs(n)<=field.limit else {return nil}
    return n
}

struct ShiftRow: View {
    let item: Adjustment
    @Binding var text: String
    var body: some View {
        HStack(spacing:6) {
            Text(item.name)
            Spacer()
            TextField(millimeters(0),text:$text)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing).monospacedDigit()
                .frame(width:82)
                .foregroundStyle(parseMM(text,item)==nil ? Color.red : Color.primary)
            Stepper(item.name,onIncrement:{change(0.1)},onDecrement:{change(-0.1)})
                .labelsHidden()
            Button {text=millimeters(0)} label: {Image(systemName:"arrow.counterclockwise")}
                .help(tr("Wyzeruj","Reset to zero")).buttonStyle(.borderless)
        }.help(item.info)
    }
    private func change(_ step:Double) {
        let v=(parseMM(text,item) ?? 0)+step
        text=millimeters(min(item.limit,max(-item.limit,v)))
    }
}

struct Preset: Identifiable, Codable {
    var id=UUID()
    let name:String
    var settings:Settings
    init(_ name:String,_ source:Settings) {
        self.name=name
        settings=source
        settings.page=1
        settings.copies=1
    }
}
