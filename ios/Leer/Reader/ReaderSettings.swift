import SwiftUI
import UIKit

enum ReaderTheme: String, Codable, CaseIterable, Identifiable {
    case auto, claro, sepia, oscuro, negro
    var id: String { rawValue }
    var name: String { ["auto": "Automático", "claro": "Claro", "sepia": "Sepia", "oscuro": "Oscuro", "negro": "Negro"][rawValue]! }

    struct Paper: Equatable { var background: Int; var text: Int; var isDark: Bool }
    func paper(deviceIsDark: Bool) -> Paper {
        switch self {
        case .auto: return deviceIsDark ? Self.oscuro.paper(deviceIsDark: true) : Self.claro.paper(deviceIsDark: false)
        case .claro: return Paper(background: 0xFFFFFF, text: 0x1C1C1A, isDark: false)
        case .sepia: return Paper(background: 0xEFE6D5, text: 0x33281B, isDark: false)
        case .oscuro: return Paper(background: 0x2B2B29, text: 0xE4E2DC, isDark: true)
        case .negro: return Paper(background: 0x000000, text: 0xD0CEC8, isDark: true)
        }
    }
}
extension UIColor {
    convenience init(rgb: Int) { self.init(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1) }
}
extension SwiftUI.Color { init(rgb: Int) { self.init(uiColor: UIColor(rgb: rgb)) } }

struct ReaderSettings: Codable, Equatable {
    static let fonts: [(name: String, family: String)] = [
        ("La del libro", ""), ("Iowan", "Iowan Old Style"), ("Georgia", "Georgia"), ("Palatino", "Palatino"), ("Athelas", "Athelas"), ("Charter", "Charter"),
        ("Seravek", "Seravek"), ("Avenir", "Avenir Next"), ("Para dislexia", "OpenDyslexic"),
    ]
    var theme = ReaderTheme.auto
    /// Empty for the one the book comes with.
    var font = "Iowan Old Style"
    /// 1 is the size the book was made with.
    var size = 1.1
    var bold = false
    var align = Align.book
    enum Align: String, Codable, CaseIterable { case book, left, justified
        var name: String { ["book": "Como el libro", "left": "A la izquierda", "justified": "Justificado"][rawValue]! }
    }
    /// Words split at the end of a line, with a dash.
    var hyphens = true
    /// nil leaves the spacing of the book.
    var spacing: Double?
    var margins = 1.0
    var scroll = false
    var animated = true
    var awake = true
    /// 1 leaves the screen as it is; less darkens the page further.
    var brightness = 1.0
    var voiceRate = 1.0
    var pdfTint = true
    /// Each page whole, one at a time; otherwise all of them in a row, to scroll through.
    var wholePages = true
    /// Touching either side goes forward.
    var oneHand = false
    var foot = Foot.pages
    enum Foot: String, Codable, CaseIterable { case pages, time, percent, none
        var name: String { ["pages": "Página", "time": "Minutos de capítulo", "percent": "Porcentaje", "none": "Nada"][rawValue]! }
    }

    static func load() -> ReaderSettings {
        // Over the usual values: what an earlier version saved lacks the newer settings.
        guard let saved = UserDefaults.standard.data(forKey: "lector").flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any],
              let usual = (try? JSONEncoder().encode(ReaderSettings())).flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any],
              let both = try? JSONSerialization.data(withJSONObject: usual.merging(saved) { $1 }) else { return .init() }
        return (try? JSONDecoder().decode(ReaderSettings.self, from: both)) ?? .init()
    }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "lector") }
}

struct SettingsSheet: View {
    @Binding var settings: ReaderSettings
    let isPDF: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        ForEach(ReaderTheme.allCases) { t in
                            let paper = t.paper(deviceIsDark: false)
                            Button { settings.theme = t } label: {
                                ZStack {
                                    if t == .auto { Circle().fill(LinearGradient(stops: [.init(color: .white, location: 0.5), .init(color: Color(rgb: 0x2B2B29), location: 0.5)], startPoint: .leading, endPoint: .trailing)) }
                                    else { Circle().fill(Color(rgb: paper.background)); Text("a").font(.system(.body, design: .serif)).foregroundStyle(Color(rgb: paper.text)) }
                                }
                                .frame(width: 40, height: 40)
                                .overlay(Circle().strokeBorder(settings.theme == t ? SwiftUI.Color.ink : .gray.opacity(0.35), lineWidth: settings.theme == t ? 2.5 : 1))
                            }
                            .buttonStyle(.plain).frame(maxWidth: .infinity)
                            .accessibilityLabel("Tema \(t.name.lowercased())").accessibilityAddTraits(settings.theme == t ? .isSelected : [])
                        }
                    }
                    HStack { Image(systemName: "sun.min"); Slider(value: $settings.brightness, in: 0.3...1).accessibilityLabel("Brillo de la página"); Image(systemName: "sun.max") }
                }
                if isPDF {
                    Section {
                        Toggle("Colores del tema en las páginas", isOn: $settings.pdfTint)
                        Toggle("Ver cada página entera", isOn: $settings.wholePages)
                    }
                } else {
                    Section {
                        Stepper(value: $settings.size, in: 0.6...2.6, step: 0.1) { LabeledContent("Tamaño", value: "\(Int((settings.size * 100).rounded())) %") }
                        Picker("Letra", selection: $settings.font) { ForEach(ReaderSettings.fonts, id: \.name) { Text($0.name).tag($0.family) } }
                        Toggle("Letra más gruesa", isOn: $settings.bold)
                        Picker("Alineación", selection: $settings.align) { ForEach(ReaderSettings.Align.allCases, id: \.self) { Text($0.name).tag($0) } }
                        Toggle("Partir palabras con guion", isOn: $settings.hyphens)
                        Picker("Interlineado", selection: $settings.spacing) {
                            Text("El del libro").tag(Double?.none)
                            ForEach([1.2, 1.4, 1.6, 1.8, 2.0], id: \.self) { Text($0.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "es")))).tag(Optional($0)) }
                        }
                        Stepper(value: $settings.margins, in: 0.5...2.5, step: 0.25) { LabeledContent("Márgenes", value: "\(Int((settings.margins * 100).rounded())) %") }
                    }
                    Section {
                        Toggle("Desplazar en vez de pasar páginas", isOn: $settings.scroll)
                        Toggle("Deslizar al pasar página", isOn: $settings.animated).disabled(settings.scroll)
                    }
                }
                Section {
                    Toggle("Avanzar tocando cualquier lado", isOn: $settings.oneHand)
                    if !isPDF { Picker("Al pie de la página", selection: $settings.foot) { ForEach(ReaderSettings.Foot.allCases, id: \.self) { Text($0.name).tag($0) } } }
                } footer: { Text("Para leer con una mano: deslizar hacia la derecha sigue volviendo atrás.") }
                Section { Toggle("Pantalla siempre encendida", isOn: $settings.awake) }
            }
            .tint(Color.leaf)
            .navigationTitle("Ajustes de lectura").navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
