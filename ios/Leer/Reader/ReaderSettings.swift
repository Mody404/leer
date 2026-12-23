import LeerCore
import SwiftUI
import UIKit

enum ReaderTheme: String, Codable, CaseIterable, Identifiable {
    case auto, claro, sepia, oscuro, negro
    var id: String { rawValue }
    var name: String { ["auto": tr("Automático"), "claro": tr("Claro"), "sepia": tr("Sepia"), "oscuro": tr("Oscuro"), "negro": tr("Negro")][rawValue]! }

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

/// How a page gives way to the next.
enum PageTurn: String, Codable, CaseIterable { case slide, fade, none
    var name: String { ["slide": tr("Deslizar"), "fade": tr("Fundido"), "none": tr("Al instante")][rawValue]! }
}

struct ReaderSettings: Codable, Equatable {
    static var fonts: [(name: String, family: String)] { [
        (tr("La del libro"), ""), ("Iowan", "Iowan Old Style"), ("Georgia", "Georgia"), ("Palatino", "Palatino"), ("Athelas", "Athelas"), ("Charter", "Charter"),
        ("Seravek", "Seravek"), ("Avenir", "Avenir Next"), (tr("Para dislexia"), "OpenDyslexic"),
    ] }
    var theme = ReaderTheme.auto
    /// Empty for the one the book comes with.
    var font = "Iowan Old Style"
    /// 1 is the size the book was made with.
    var size = 1.1
    var bold = false
    var align = Align.book
    enum Align: String, Codable, CaseIterable { case book, left, justified
        var name: String { ["book": tr("Como el libro"), "left": tr("A la izquierda"), "justified": tr("Justificado")][rawValue]! }
    }
    /// Words split at the end of a line, with a dash.
    var hyphens = true
    /// nil leaves the spacing of the book.
    var spacing: Double?
    /// Extra room between letters, words and paragraphs. 0 leaves what the book has.
    var letters = 0.0
    var words = 0.0
    var paragraphs = 0.0
    var margins = 1.0
    var columns = Columns.auto
    enum Columns: String, Codable, CaseIterable { case auto, one, two
        var name: String { ["auto": tr("Automático"), "one": tr("Una"), "two": tr("Dos")][rawValue]! }
    }
    var scroll = false
    var turn = PageTurn.slide
    var haptic = false
    /// How much of the width each side takes to turn the page.
    var side = 0.3
    /// Two quick taps bring up the bars wherever they land.
    var doubleTap = true
    var awake = true
    /// 1 leaves the screen as it is; less darkens the page further.
    var brightness = 1.0
    var warm = Warm.never
    enum Warm: String, Codable, CaseIterable { case never, always, hours
        var name: String { ["never": tr("Nunca"), "always": tr("Siempre"), "hours": tr("Por la noche")][rawValue]! }
    }
    var warmth = 0.4
    /// In minutes since midnight.
    var warmFrom = 21 * 60
    var warmTo = 7 * 60
    /// A clear band to follow the lines with, and how many points it is tall.
    var ruler = false
    var rulerHeight = 84.0
    /// Points a second, when the text moves by itself.
    var scrollSpeed = 28.0
    var voiceRate = 1.0
    var pdfTint = true
    var pdfTrim = false
    /// Two pages side by side where they fit.
    var pdfPair = false
    /// Each page whole, one at a time; otherwise all of them in a row, to scroll through.
    var wholePages = true
    /// Touching either side goes forward.
    var oneHand = false
    /// Whether the screen turns with the phone.
    var way = Way.free
    enum Way: String, Codable, CaseIterable { case free, upright, side
        var name: String { ["free": tr("Libre"), "upright": tr("En vertical"), "side": tr("En horizontal")][rawValue]! }
    }
    /// Minutes of reading after which to suggest a rest. 0 for never.
    var rest = 0
    /// A finger along the left edge changes the brightness.
    var edgeLight = false
    /// A swipe down puts a bookmark, or takes it away.
    var swipeMark = false
    /// The pencil over the text of an epub, and over a PDF: there it writes or highlights.
    var pencilMarks = true
    var pencilWrites = true
    var foot = Foot.pages
    enum Foot: String, Codable, CaseIterable { case pages, time, book, percent, none
        var name: String { ["pages": tr("Página"), "time": tr("Tiempo de capítulo"), "book": tr("Tiempo de libro"), "percent": tr("Porcentaje"), "none": tr("Nada")][rawValue]! }
    }

    /// A book can have settings of its own. Any other goes by the ones for all.
    private static func key(_ bookId: String?) -> String { bookId.map { "lector-\($0)" } ?? "lector" }
    static func hasOwn(_ bookId: String) -> Bool { UserDefaults.standard.data(forKey: key(bookId)) != nil }
    static func load(for bookId: String? = nil) -> ReaderSettings {
        (bookId.flatMap { UserDefaults.standard.data(forKey: key($0)) } ?? UserDefaults.standard.data(forKey: key(nil))).map(read) ?? .init()
    }
    func save(for bookId: String? = nil) { UserDefaults.standard.set(data, forKey: Self.key(bookId)) }
    static func forgetOwn(_ bookId: String) { UserDefaults.standard.removeObject(forKey: key(bookId)) }
    var data: Data? { try? JSONEncoder().encode(self) }

    static func read(_ data: Data) -> ReaderSettings {
        // Over the usual values: what an earlier version saved lacks the newer settings.
        guard var saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let usual = (try? JSONEncoder().encode(ReaderSettings())).flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any] else { return .init() }
        // It used to be a yes or no.
        if saved["turn"] == nil, let slides = saved["animated"] as? Bool, !slides { saved["turn"] = PageTurn.none.rawValue }
        func settings(_ values: [String: Any]) -> ReaderSettings? { (try? JSONSerialization.data(withJSONObject: values)).flatMap { try? JSONDecoder().decode(ReaderSettings.self, from: $0) } }
        if let all = settings(usual.merging(saved) { $1 }) { return all }
        // One that is not understood, perhaps from a later version, must not take the rest with it.
        var good = usual
        for (key, value) in saved {
            var trial = good
            trial[key] = value
            if settings(trial) != nil { good = trial }
        }
        return settings(good) ?? .init()
    }

    /// Whether the book is shown just as with these others: they differ, if at all, in what lies over the page or in how it is touched.
    func showsSame(as o: ReaderSettings) -> Bool {
        var a = self
        a.brightness = o.brightness; a.ruler = o.ruler; a.rulerHeight = o.rulerHeight; a.rest = o.rest; a.awake = o.awake; a.way = o.way
        a.haptic = o.haptic; a.side = o.side; a.oneHand = o.oneHand; a.doubleTap = o.doubleTap; a.turn = o.turn
        a.edgeLight = o.edgeLight; a.swipeMark = o.swipeMark; a.pencilMarks = o.pencilMarks; a.pencilWrites = o.pencilWrites
        return a == o
    }

    /// Takes the look of another, and nothing about how the pages are turned.
    mutating func wear(_ o: ReaderSettings) {
        theme = o.theme; font = o.font; size = o.size; bold = o.bold; align = o.align; hyphens = o.hyphens
        spacing = o.spacing; letters = o.letters; words = o.words; paragraphs = o.paragraphs; margins = o.margins; columns = o.columns
        brightness = o.brightness; warm = o.warm; warmth = o.warmth; warmFrom = o.warmFrom; warmTo = o.warmTo
    }

    var isNight: Bool {
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        return Warmth.isNight((now.hour ?? 0) * 60 + (now.minute ?? 0), from: warmFrom, to: warmTo)
    }
    func warmthNow(night: Bool) -> Double {
        // Without colour, a warm light would only be a darker one.
        !Appearance.shared.stillness && (warm == .always || (warm == .hours && night)) ? warmth : 0
    }
    func paper(deviceIsDark: Bool, night: Bool) -> ReaderTheme.Paper {
        var p = theme.paper(deviceIsDark: deviceIsDark)
        let w = warmthNow(night: night)
        p.background = Warmth.tint(p.background, w)
        p.text = Warmth.tint(p.text, w)
        return p
    }
}

/// A look with a name, to put on in one tap.
struct ReadingProfile: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    /// Without one, it only changes the colours: that is how the first two come.
    var look: Data?

    func applied(to now: ReaderSettings) -> ReaderSettings {
        var s = now
        if let look { s.wear(ReaderSettings.read(look)); return s }
        let night = id == "noche"
        s.theme = night ? .oscuro : .claro
        s.warm = night ? .always : .never
        s.brightness = night ? 0.8 : 1
        return s
    }
}

@MainActor
final class Profiles: ObservableObject {
    static let shared = Profiles()
    @Published private(set) var list: [ReadingProfile] { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: "perfiles") } }

    private init() {
        let saved = UserDefaults.standard.data(forKey: "perfiles").flatMap { try? JSONDecoder().decode([ReadingProfile].self, from: $0) }
        list = saved ?? [ReadingProfile(id: "dia", name: tr("Día")), ReadingProfile(id: "noche", name: tr("Noche"))]
    }
    func add(_ name: String, _ s: ReaderSettings) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        // The same name again means putting it up to date.
        if let i = list.firstIndex(where: { $0.name.lowercased() == n.lowercased() }) { list[i].look = s.data; return }
        list.append(ReadingProfile(id: UUID().uuidString, name: String(n.prefix(24)), look: s.data))
    }
    func update(_ p: ReadingProfile, _ s: ReaderSettings) { if let i = list.firstIndex(where: { $0.id == p.id }) { list[i].look = s.data } }
    func remove(_ p: ReadingProfile) { list.removeAll { $0.id == p.id } }
}
