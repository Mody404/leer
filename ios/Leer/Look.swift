import LeerCore
import SwiftUI
import UIKit

/// How the blocks of a screen are set apart from the page.
enum Blocks { case filled, outlined, ruled }

/// The colours of the whole app. Each has its day and its night.
struct Skin: Identifiable {
    enum Part: Int { case page, surface, ink, quiet, soft, leaf }
    let id: String, title: Phrase
    var name: String { tr(title) }
    let light: [Int], dark: [Int]
    /// What goes with it, until something else is chosen.
    var face = Face.serif, shelf = ShelfLayout.grid, corners = Corners.soft
    var heavy = false
    var blocks = Blocks.filled
    /// Made for the dark: it stays so by day too.
    var alwaysDark = false
    /// What is pressed takes the accent, and not the colour of the letters.
    var lively = false

    func color(_ p: Part) -> UIColor {
        let l = UIColor(rgb: light[p.rawValue]), d = UIColor(rgb: dark[p.rawValue])
        return UIColor { $0.userInterfaceStyle == .dark ? d : l }
    }
    private static let midnight = [0x0F1626, 0x1A2338, 0xF1EAD9, 0xA3ABBD, 0x2A3550, 0xD9B26A]
    static let all: [Skin] = [
        // The one of the brand, and the first one there is.
        Skin(id: "ratona", title: Phrase("Ratona"), light: [0xFFF1F4, 0xFFFFFF, 0x1B1A4B, 0x5C5A80, 0xFFDBE5, 0x2446D8], dark: [0x14133A, 0x201F52, 0xFFF1F4, 0xB3B0D9, 0x302E6B, 0x9DB1FF], lively: true),
        Skin(id: "piedra", title: Phrase("Piedra"), light: [0xF2F1EE, 0xFFFFFF, 0x1C1C1A, 0x676661, 0xE8E6E1, 0x5C6955], dark: [0x161615, 0x222220, 0xECEAE4, 0xA3A19A, 0x2C2B28, 0x9DAC93]),
        Skin(id: "papel", title: Phrase("Papel"), light: [0xF5EEDF, 0xFFFBF2, 0x2E2519, 0x6F614A, 0xE9DFCB, 0x8A5A2B], dark: [0x1D1812, 0x2A241C, 0xEFE5D3, 0xAD9F88, 0x362E24, 0xD3A26B], shelf: .big),
        Skin(id: "bosque", title: Phrase("Bosque"), light: [0xE9EFE8, 0xFFFFFF, 0x16241B, 0x57685C, 0xDAE4DA, 0x2F6B47], dark: [0x0F1712, 0x1A241D, 0xE3ECE4, 0x93A598, 0x25322A, 0x7FBF97]),
        Skin(id: "mar", title: Phrase("Mar"), light: [0xE8EEF4, 0xFFFFFF, 0x13212E, 0x566675, 0xD8E2EB, 0x1F5F93], dark: [0x0E151C, 0x19232D, 0xE2EAF1, 0x91A2B2, 0x243240, 0x7DB3DE], face: .sans, shelf: .list),
        Skin(id: "rosa", title: Phrase("Rosa"), light: [0xF7ECEE, 0xFFFFFF, 0x2C1A1F, 0x775D64, 0xEEDCE0, 0xA8425F], dark: [0x1A1214, 0x281C20, 0xF2E4E7, 0xB3989F, 0x37272C, 0xE594AB], face: .rounded, shelf: .big),
        Skin(id: "lavanda", title: Phrase("Lavanda"), light: [0xEFECF6, 0xFFFFFF, 0x211B30, 0x655D78, 0xE1DCED, 0x6550A3], dark: [0x14111C, 0x201C2B, 0xE9E5F2, 0xA098B3, 0x2E293C, 0xB19FE6], face: .rounded),
        Skin(id: "tinta", title: Phrase("Tinta"), light: [0xFFFFFF, 0xF2F2F2, 0x000000, 0x4A4A4A, 0xE2E2E2, 0x000000], dark: [0x000000, 0x161616, 0xFFFFFF, 0xB5B5B5, 0x2A2A2A, 0xFFFFFF], face: .sans, shelf: .list),
        Skin(id: "medianoche", title: Phrase("Medianoche"), light: midnight, dark: midnight, shelf: .big, alwaysDark: true),
        Skin(id: "cartel", title: Phrase("Cartel"), light: [0xF5C83B, 0xFFE9A8, 0x141414, 0x4F4210, 0xDDB02A, 0x9E1F17], dark: [0x141414, 0x211F18, 0xF5C83B, 0xC2AC66, 0x39331F, 0xFF7A5C],
             face: .sans, shelf: .big, corners: .square, heavy: true, blocks: .outlined),
        Skin(id: "periodico", title: Phrase("Periódico"), light: [0xFAFAF7, 0xEFEFEA, 0x111111, 0x5C5C58, 0xDEDED8, 0xA61B1B], dark: [0x121211, 0x20201E, 0xEDEDE8, 0xA6A6A0, 0x33332F, 0xE8837A],
             shelf: .list, corners: .square, heavy: true, blocks: .ruled),
    ]
}
enum Face: String, CaseIterable { case serif, sans, rounded
    var name: String { ["serif": tr("Clásica"), "sans": tr("Moderna"), "rounded": tr("Redonda")][rawValue]! }
    var design: Font.Design { self == .serif ? .serif : self == .rounded ? .rounded : .default }
    var systemDesign: UIFontDescriptor.SystemDesign { self == .serif ? .serif : self == .rounded ? .rounded : .default }
}
enum ShelfLayout: String, CaseIterable { case grid, big, list
    var name: String { ["grid": tr("Portadas"), "big": tr("Portadas grandes"), "list": tr("Lista")][rawValue]! }
    var icon: String { ["grid": "square.grid.3x2", "big": "square.grid.2x2", "list": "list.bullet"][rawValue]! }
}
/// How round the covers are, and with them the buttons and blocks.
enum Corners: String, CaseIterable { case square, soft, round
    var name: String { ["square": tr("Rectas"), "soft": tr("Suaves"), "round": tr("Redondas")][rawValue]! }
    func cover(_ width: CGFloat) -> CGFloat {
        switch self {
        case .square: return 0
        case .soft: return width > 60 ? 6 : 4
        case .round: return width > 60 ? 16 : 9
        }
    }
    var block: CGFloat { self == .square ? 0 : self == .soft ? 18 : 24 }
    /// For buttons and labels: round ends, unless nothing is round.
    static var pill: AnyShape { Appearance.shared.corners == .square ? AnyShape(Rectangle()) : AnyShape(Capsule()) }
}

/// How the person wants the app to look, on this device.
final class Appearance: ObservableObject {
    static let shared = Appearance()
    @Published private(set) var skin: Skin
    @Published var face: Face { didSet { save() } }
    @Published var shelf: ShelfLayout { didSet { save() } }
    @Published var corners: Corners { didSet { save() } }
    /// A colour of their own in place of the template's, as 0xRRGGBB.
    @Published var accent: Int? { didSet { save() } }
    /// nil follows the device.
    @Published var dark: Bool? { didSet { save() } }
    /// Like electronic ink: never, only in the open book, or always.
    @Published var paper: PaperMode { didSet { save() } }
    /// How white the white of the paper is.
    @Published var white: Double { didSet { UserDefaults.standard.set(white, forKey: "papel-blanco") } }
    /// The open book, for the paper that is only for reading.
    @Published var bookOpen = false
    /// The colours there are now: on paper, greys.
    var worn: Skin { paper == .all ? .ink : skin }
    var stillness: Bool { paper == .all || paper == .reading && bookOpen }
    /// The accent as it can be read by day and by night.
    private(set) var leaf: (light: Int, dark: Int) = (0, 0)

    private init() {
        let d = UserDefaults.standard
        // Piedra was the first one until the app had a name of its own: whoever had not left it goes on to the new one, once.
        if !d.bool(forKey: "marca-ratona") { d.set(true, forKey: "marca-ratona"); if d.string(forKey: "aspecto") == "piedra" { d.removeObject(forKey: "aspecto") } }
        let s = Skin.all.first { $0.id == d.string(forKey: "aspecto") } ?? Skin.all[0]
        skin = s
        face = d.string(forKey: "letra").flatMap(Face.init) ?? s.face
        shelf = d.string(forKey: "vista").flatMap(ShelfLayout.init) ?? s.shelf
        corners = d.string(forKey: "esquinas").flatMap(Corners.init) ?? s.corners
        accent = d.object(forKey: "acento") as? Int
        dark = d.object(forKey: "noche") as? Bool
        paper = d.string(forKey: "papel-modo").flatMap(PaperMode.init) ?? .off
        white = (d.object(forKey: "papel-blanco") as? Double).map { min(1, max(0.6, $0)) } ?? 0.9
        dress()
    }
    func choose(_ s: Skin) { skin = s; face = s.face; shelf = s.shelf; corners = s.corners; save() }
    var scheme: ColorScheme? {
        if worn.alwaysDark { return .dark }
        return dark.map { $0 ? .dark : .light }
    }
    /// How the titles were last dressed: it is asked each time the root is drawn.
    private var titled = ""
    /// Everything that is on screen is drawn again when this changes.
    var signature: String { "\(skin.id)-\(face.rawValue)-\(corners.rawValue)-\(accent ?? -1)-\(paper == .all)" }
    private func save() {
        let d = UserDefaults.standard
        d.set(skin.id, forKey: "aspecto"); d.set(face.rawValue, forKey: "letra"); d.set(shelf.rawValue, forKey: "vista"); d.set(corners.rawValue, forKey: "esquinas")
        if let dark { d.set(dark, forKey: "noche") } else { d.removeObject(forKey: "noche") }
        if let accent { d.set(accent, forKey: "acento") } else { d.removeObject(forKey: "acento") }
        d.set(paper.rawValue, forKey: "papel-modo")
        dress()
    }
    private func dress() {
        let usual = Skin.Part.leaf.rawValue, skin = worn
        if let accent, paper != .all { leaf = (Tone.readable(accent, on: skin.light[0]), Tone.readable(accent, on: skin.dark[0])) }
        else { leaf = (skin.light[usual], skin.dark[usual]) }
    }
    /// The large title at the top of each screen, in the letter of the rest. Bars take it when they are made.
    @MainActor func dressTitles() {
        let now = signature + UIApplication.shared.preferredContentSizeCategory.rawValue
        guard titled != now else { return }
        titled = now
        let base = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .largeTitle)
        let shaped = base.withDesign(face.systemDesign) ?? base
        let weight: UIFont.Weight = worn.heavy ? .black : .bold
        let traits: [UIFontDescriptor.TraitKey: Any] = [.weight: weight]
        let font = UIFont(descriptor: shaped.addingAttributes([.traits: traits]), size: 0)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: worn.color(.ink)]
        UINavigationBar.appearance().largeTitleTextAttributes = attributes
    }
}

extension Color {
    private static func of(_ p: Skin.Part) -> Color { Color(uiColor: Appearance.shared.worn.color(p)) }
    private static func pair(_ light: Int, _ dark: Int) -> Color { Color(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? dark : light) }) }
    static var page: Color { of(.page) }
    static var surface: Color { of(.surface) }
    static var ink: Color { of(.ink) }
    static var quiet: Color { of(.quiet) }
    static var soft: Color { of(.soft) }
    static var leaf: Color { let l = Appearance.shared.leaf; return pair(l.light, l.dark) }
    /// For what is written on top of `ink`.
    static var onInk: Color {
        let s = Appearance.shared.worn, ink = Skin.Part.ink.rawValue
        return pair(Tone.over(s.light[ink]), s.dark[0])
    }
    /// The ground of what is pressed or chosen, and what is written on it.
    static var main: Color { Appearance.shared.worn.lively ? leaf : ink }
    static var onMain: Color { Appearance.shared.worn.lively ? onLeaf : onInk }
    /// For what is erased and what went wrong. The red of the system cannot be read as words on a light page, least of all on a yellow one.
    static var danger: Color {
        let s = Appearance.shared.worn
        // On the darkest thing it lies on by day and the lightest by night, so that it can be read on all of them.
        let ground = Skin.Part.soft.rawValue
        return pair(Tone.readable(0xB3261E, on: s.light[ground], least: 4.6), Tone.readable(0xFF8A80, on: s.dark[ground], least: 4.6))
    }
    /// For what is written on top of `leaf`.
    static var onLeaf: Color { let l = Appearance.shared.leaf; return pair(Tone.over(l.light), Tone.over(l.dark)) }
}
extension Font {
    /// For titles, in the letter chosen for the app.
    static func title(_ style: Font.TextStyle) -> Font {
        let look = Appearance.shared
        return .system(style, design: look.face.design).weight(look.worn.heavy ? .black : .medium)
    }
    static func title(size: CGFloat, weight: Font.Weight = .medium) -> Font {
        let look = Appearance.shared
        return .system(size: size, weight: look.worn.heavy ? .black : weight, design: look.face.design)
    }
}

/// A book cover. Until (or unless) the image arrives, a quiet coloured block with the title.
struct Cover: View {
    let book: Book
    var width: CGFloat = 104
    /// Told of the picture once there is one.
    var arrived: ((UIImage) -> Void)?
    @State private var image: UIImage?
    @State private var imageOf = ""
    @Environment(\.accessibilityReduceMotion) private var still

    private static let colors: [Int] = [0x7E4A42, 0x4C6159, 0x55555A, 0x4B5F73, 0x5F6B52, 0x6B5C70, 0x84705A, 0x75525B, 0x4F566E]
    /// Always the same one for the same book.
    static func tone(_ id: String) -> Color {
        var hash = 0
        for c in id.unicodeScalars { hash = (hash &* 31 &+ Int(c.value)) & 0xFFFFFF }
        return Color(rgb: colors[hash % colors.count])
    }
    private var color: Color { Self.tone(book.id) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Appearance.shared.corners.cover(width)) }
    private var size: Int { width > 150 ? 480 : 240 }

    var body: some View {
        ZStack {
            color
            if let image = image ?? Covers.shared.cached(book.id, width: size) {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            } else {
                VStack(alignment: .leading) {
                    Text(book.title).font(.title(size: max(8, width / 8)))
                    Spacer(minLength: 0)
                    if width >= 90, let author = book.authors.first { Text(author).font(.system(size: width / 11)).opacity(0.8) }
                }
                .foregroundStyle(.white)
                .padding(width / 9)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(shape)
        // Under it and not of it: the shadow of a plain shape does not have to be worked out again as it scrolls.
        .background { shape.inset(by: 0.5).fill(color).shadow(color: .black.opacity(0.16), radius: width / 14, y: width / 20) }
        .task(id: "\(book.id)-\(size)-\(book.coverV ?? 0)") { await load() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(book.title)
        .accessibilityAddTraits(.isImage)
    }

    private func load() async {
        Covers.shared.hear(book)
        if imageOf != book.id { image = nil; imageOf = book.id }
        if let ready = Covers.shared.cached(book.id, width: size) { image = ready; arrived?(ready); return }
        let found = await Covers.shared.cover(book.id, width: size)
        guard !Task.isCancelled else { return }
        withAnimation(still ? nil : .easeOut(duration: 0.2)) { image = found }
        if let found { arrived?(found) }
    }
}

struct Meter: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Color.soft).overlay(alignment: .leading) { Capsule().fill(Color.leaf).frame(width: g.size.width * min(1, max(0, value))) }
        }
        .frame(height: 4).springs(on: value).accessibilityHidden(true)
    }
}

/// The name of a row of books, and whether it leads to more of them.
struct Heading: View {
    let title: String
    var more = false
    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading).accessibilityAddTraits(.isHeader)
            if more { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet).accessibilityHidden(true) }
        }
    }
}

/// How far along a book is, in few words. Nothing when it has not been started.
struct ReadState: View {
    let book: Book
    var body: some View {
        if book.finished == true { Label(tr("Leído"), systemImage: "checkmark").font(.caption2).foregroundStyle(Color.leaf) }
        else if let p = book.progress, p > 0 { Meter(value: p) }
    }
}

/// The shape of what is about to arrive.
struct Ghost: View {
    var width: CGFloat?
    var height: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: min(Appearance.shared.corners.block, height / 3)).fill(Color.soft).frame(width: width, height: height).accessibilityHidden(true)
    }
}
struct GhostRow: View {
    var width: CGFloat = 104
    var body: some View {
        HStack(spacing: 16) { ForEach(0..<8, id: \.self) { _ in Ghost(width: width, height: width * 1.5) } }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading).clipped()
            .accessibilityElement(children: .ignore).accessibilityLabel(tr("Cargando"))
    }
}

/// What to show where there is nothing to show.
struct Blank<Action: View>: View {
    let icon: String, title: String
    var text = ""
    @ViewBuilder var action: () -> Action
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 34, weight: .light)).foregroundStyle(Color.quiet).accessibilityHidden(true)
            Text(title).font(.title(.title3)).foregroundStyle(Color.ink)
            if !text.isEmpty { Text(text).font(.subheadline).foregroundStyle(Color.quiet) }
            action()
        }
        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 420).padding(32).frame(maxWidth: .infinity)
    }
}
extension Blank where Action == EmptyView {
    init(icon: String, title: String, text: String = "") { self.init(icon: icon, title: title, text: text) { EmptyView() } }
}

/// Tries again what had failed when the app comes back to the screen.
private struct WhenBack: ViewModifier {
    let failed: Bool
    let load: () async -> Void
    @EnvironmentObject private var model: AppModel
    func body(content: Content) -> some View {
        content.onChange(of: model.returned) { _ in if failed { Task { await load() } } }
    }
}
extension View {
    func whenBack(_ failed: Bool, _ load: @escaping () async -> Void) -> some View { modifier(WhenBack(failed: failed, load: load)) }
}

/// Something did not work, and the way to try again.
struct Trouble: View {
    let text: String
    let retry: () async -> Void
    @State private var trying = false
    var body: some View {
        HStack(spacing: 12) {
            Text(text).font(.subheadline).foregroundStyle(Color.quiet).frame(maxWidth: .infinity, alignment: .leading)
            Button {
                guard !trying else { return }
                trying = true
                Task { await retry(); trying = false }
            } label: { DoingLabel(text: tr("Reintentar"), state: trying ? .going : .nothing) }
                .buttonStyle(.quiet)
        }
        .card()
    }
}

extension View {
    /// Where the links of every tab lead.
    func destinations() -> some View {
        navigationDestination(for: Book.self) { BookView(summary: $0) }
            .navigationDestination(for: Shelf.self) { LibraryView(query: $0.query, title: $0.title) }
            .navigationDestination(for: GenreRoom.self) { GenreView(genre: $0.genre) }
            .navigationDestination(for: Room.self) { $0.view }
            .navigationDestination(for: Managing.self) { ManagedBookView(id: $0.id) }
            .navigationDestination(for: Office.self) { $0.view }
            .navigationDestination(for: SeriesRoom.self) { SeriesView(name: $0.name) }
    }
    /// What can be done with a book by holding its cover.
    func bookMenu(_ b: Book, notForMe: (() -> Void)? = nil) -> some View { modifier(BookActions(book: b, notForMe: notForMe)) }
    /// `tall` takes all the height it is given, to end level with the block beside it.
    func card(tall: Bool = false) -> some View { modifier(Card(tall: tall)) }
}

private struct Card: ViewModifier {
    var tall = false
    func body(content: Content) -> some View {
        let look = Appearance.shared
        let shape = RoundedRectangle(cornerRadius: look.corners.block)
        switch look.skin.blocks {
        case .filled:
            content.foregroundStyle(Color.ink).environment(\.onSurface, true).padding(16).frame(maxWidth: .infinity, maxHeight: tall ? .infinity : nil, alignment: .topLeading).background(Color.surface, in: shape)
        case .outlined:
            content.foregroundStyle(Color.ink).environment(\.onSurface, true).padding(16).frame(maxWidth: .infinity, maxHeight: tall ? .infinity : nil, alignment: .topLeading).background(Color.surface, in: shape).overlay(shape.strokeBorder(Color.ink, lineWidth: 2))
        case .ruled:
            content.foregroundStyle(Color.ink).padding(.vertical, 16).frame(maxWidth: .infinity, maxHeight: tall ? .infinity : nil, alignment: .topLeading)
                .overlay(alignment: .top) { Rectangle().fill(Color.ink).frame(height: 1) }
        }
    }
}

extension Int {
    /// With its thousands apart as the language of the app does it, which may not be that of the device.
    var written: String { formatted(.number.locale(Language.locale)) }
}

/// A form, or a list, on the paper of the app and not on the grey of the system.
struct PageForm<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View { Form { Group { content() }.environment(\.onSurface, true).listRowBackground(Color.surface) }.scrollContentBackground(.hidden).background(Color.page) }
}
struct PageList<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View { List { Group { content() }.environment(\.onSurface, true).listRowBackground(Color.surface) }.scrollContentBackground(.hidden).background(Color.page) }
}

/// Screens that do not depend on a book.
enum Room: Hashable {
    case genres, writers, gaps, reportPick, wished, notebook, words, lists, liked, list(String), auto(AutoList), year, achievements, profile, requests, asking(String), notices, duel
    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .genres: GenresView()
        case .writers: WritersView()
        case .gaps: GapsView()
        case .reportPick: ReportPickView()
        case .wished: WishedView()
        case .notebook: NotebookView()
        case .words: WordsView()
        case .lists: ListsView()
        case .liked: LikedView()
        case .list(let id): ListView(id: id)
        case .auto(let list): AutoListView(list: list)
        case .year: YearView()
        case .achievements: AchievementsView()
        case .duel: DuelView()
        case .profile: ProfileView()
        case .requests: RequestsView()
        case .asking(let text): RequestsView(typed: text)
        case .notices: NoticesView()
        }
    }
}

/// All the books by an author, in a series or in a category.
struct Shelf: Hashable {
    var title: String
    var author: String?, series: String?, category: String?
    var query: Query { Query(category: category, author: author, series: series) }
}
