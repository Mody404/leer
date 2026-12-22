import LeerCore
import SwiftUI

/// The colours of the whole app. Each has its day and its night.
struct Skin: Identifiable {
    enum Part: Int { case page, surface, ink, quiet, soft, leaf }
    let id: String, name: String
    let light: [Int], dark: [Int]
    /// What goes with it, until something else is chosen.
    var face = Face.serif, shelf = ShelfLayout.grid

    func color(_ p: Part) -> UIColor {
        let l = UIColor(rgb: light[p.rawValue]), d = UIColor(rgb: dark[p.rawValue])
        return UIColor { $0.userInterfaceStyle == .dark ? d : l }
    }
    static let all = [
        Skin(id: "piedra", name: "Piedra", light: [0xF2F1EE, 0xFFFFFF, 0x1C1C1A, 0x6A6964, 0xE8E6E1, 0x5C6955], dark: [0x161615, 0x222220, 0xECEAE4, 0xA3A19A, 0x2C2B28, 0x9DAC93]),
        Skin(id: "papel", name: "Papel", light: [0xF5EEDF, 0xFFFBF2, 0x2E2519, 0x75674F, 0xE9DFCB, 0x8A5A2B], dark: [0x1D1812, 0x2A241C, 0xEFE5D3, 0xAD9F88, 0x362E24, 0xD3A26B], shelf: .big),
        Skin(id: "bosque", name: "Bosque", light: [0xE9EFE8, 0xFFFFFF, 0x16241B, 0x5A6B5F, 0xDAE4DA, 0x2F6B47], dark: [0x0F1712, 0x1A241D, 0xE3ECE4, 0x93A598, 0x25322A, 0x7FBF97]),
        Skin(id: "mar", name: "Mar", light: [0xE8EEF4, 0xFFFFFF, 0x13212E, 0x566675, 0xD8E2EB, 0x1F5F93], dark: [0x0E151C, 0x19232D, 0xE2EAF1, 0x91A2B2, 0x243240, 0x7DB3DE], face: .sans, shelf: .list),
        Skin(id: "rosa", name: "Rosa", light: [0xF7ECEE, 0xFFFFFF, 0x2C1A1F, 0x7A5F66, 0xEEDCE0, 0xA8425F], dark: [0x1A1214, 0x281C20, 0xF2E4E7, 0xB3989F, 0x37272C, 0xE594AB], face: .rounded, shelf: .big),
        Skin(id: "lavanda", name: "Lavanda", light: [0xEFECF6, 0xFFFFFF, 0x211B30, 0x675F7A, 0xE1DCED, 0x6550A3], dark: [0x14111C, 0x201C2B, 0xE9E5F2, 0xA098B3, 0x2E293C, 0xB19FE6], face: .rounded),
        Skin(id: "tinta", name: "Tinta", light: [0xFFFFFF, 0xF2F2F2, 0x000000, 0x4A4A4A, 0xE2E2E2, 0x000000], dark: [0x000000, 0x161616, 0xFFFFFF, 0xB5B5B5, 0x2A2A2A, 0xFFFFFF], face: .sans, shelf: .list),
    ]
}
enum Face: String, CaseIterable { case serif, sans, rounded
    var name: String { ["serif": "Clásica", "sans": "Moderna", "rounded": "Redonda"][rawValue]! }
    var design: Font.Design { self == .serif ? .serif : self == .rounded ? .rounded : .default }
}
enum ShelfLayout: String, CaseIterable { case grid, big, list
    var name: String { ["grid": "Portadas", "big": "Portadas grandes", "list": "Lista"][rawValue]! }
    var icon: String { ["grid": "square.grid.3x2", "big": "square.grid.2x2", "list": "list.bullet"][rawValue]! }
}

/// How the person wants the app to look, on this device.
final class Appearance: ObservableObject {
    static let shared = Appearance()
    @Published private(set) var skin: Skin
    @Published var face: Face { didSet { save() } }
    @Published var shelf: ShelfLayout { didSet { save() } }
    /// nil follows the device.
    @Published var dark: Bool? { didSet { save() } }

    private init() {
        let d = UserDefaults.standard, s = Skin.all.first { $0.id == d.string(forKey: "aspecto") } ?? Skin.all[0]
        skin = s
        face = d.string(forKey: "letra").flatMap(Face.init) ?? s.face
        shelf = d.string(forKey: "vista").flatMap(ShelfLayout.init) ?? s.shelf
        dark = d.object(forKey: "noche") as? Bool
    }
    func choose(_ s: Skin) { skin = s; face = s.face; shelf = s.shelf; save() }
    /// Everything that is on screen is drawn again when this changes.
    var signature: String { skin.id + face.rawValue }
    private func save() {
        let d = UserDefaults.standard
        d.set(skin.id, forKey: "aspecto"); d.set(face.rawValue, forKey: "letra"); d.set(shelf.rawValue, forKey: "vista"); d.set(dark, forKey: "noche")
    }
}

extension Color {
    private static func of(_ p: Skin.Part) -> Color { Color(uiColor: Appearance.shared.skin.color(p)) }
    static var page: Color { of(.page) }
    static var surface: Color { of(.surface) }
    static var ink: Color { of(.ink) }
    static var quiet: Color { of(.quiet) }
    static var soft: Color { of(.soft) }
    static var leaf: Color { of(.leaf) }
    /// For what is written on top of `ink` or `leaf`.
    static var onInk: Color { Color(uiColor: UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? Appearance.shared.skin.dark[0] : 0xFFFFFF) }) }
}
extension Font {
    /// For titles, in the letter chosen for the app.
    static func title(_ style: Font.TextStyle) -> Font { .system(style, design: Appearance.shared.face.design) }
    static func title(size: CGFloat, weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: Appearance.shared.face.design) }
}

struct Filled: ButtonStyle {
    var secondary = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .padding(.horizontal, 18).frame(minHeight: 48)
            .background(secondary ? Color.surface : .ink, in: Capsule())
            .foregroundStyle(secondary ? Color.ink : .onInk)
            .opacity(!enabled ? 0.45 : configuration.isPressed ? 0.75 : 1)
    }
}

/// A book cover. Until (or unless) the image arrives, a quiet coloured block with the title.
struct Cover: View {
    let book: Book
    var width: CGFloat = 104
    @EnvironmentObject private var downloads: Downloads
    @State private var image: UIImage?

    private static let colors: [Int] = [0x7E4A42, 0x4C6159, 0x55555A, 0x4B5F73, 0x5F6B52, 0x6B5C70, 0x84705A, 0x75525B, 0x4F566E]
    /// Always the same one for the same book.
    private var color: Color {
        var hash = 0
        for c in book.id.unicodeScalars { hash = (hash &* 31 &+ Int(c.value)) & 0xFFFFFF }
        return Color(rgb: Self.colors[hash % Self.colors.count])
    }
    private var size: Int { width > 150 ? 480 : 240 }

    var body: some View {
        ZStack {
            color
            if let image = image ?? downloads.cached(book.id, width: size) {
                Image(uiImage: image).resizable().scaledToFill()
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
        .clipShape(RoundedRectangle(cornerRadius: width > 60 ? 6 : 4))
        .shadow(color: .black.opacity(0.16), radius: width / 14, y: width / 20)
        .task(id: book.id) { image = await downloads.cover(book.id, width: size) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(book.title)
        .accessibilityAddTraits(.isImage)
    }
}

struct Meter: View {
    let value: Double
    var body: some View {
        GeometryReader { g in
            Capsule().fill(Color.soft).overlay(alignment: .leading) { Capsule().fill(Color.leaf).frame(width: g.size.width * min(1, max(0, value))) }
        }
        .frame(height: 4).accessibilityHidden(true)
    }
}

/// What to show where there is nothing to show.
struct Blank<Action: View>: View {
    let icon: String, title: String
    var text = ""
    @ViewBuilder var action: () -> Action
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 34, weight: .light)).foregroundStyle(Color.quiet)
            Text(title).font(.headline)
            if !text.isEmpty { Text(text).font(.subheadline).foregroundStyle(Color.quiet) }
            action()
        }
        .multilineTextAlignment(.center).padding(32).frame(maxWidth: .infinity)
    }
}
extension Blank where Action == EmptyView {
    init(icon: String, title: String, text: String = "") { self.init(icon: icon, title: title, text: text) { EmptyView() } }
}

extension View {
    /// Where the links of every tab lead.
    func destinations() -> some View {
        navigationDestination(for: Book.self) { BookView(summary: $0) }
            .navigationDestination(for: Shelf.self) { LibraryView(query: $0.query, title: $0.title) }
    }
    /// What can be done with a book by holding its cover.
    func bookMenu(_ b: Book) -> some View { modifier(BookMenu(book: b)) }
    func card() -> some View { padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.surface, in: RoundedRectangle(cornerRadius: 18)) }
}

/// All the books by an author, in a series or in a category.
struct Shelf: Hashable {
    var title: String
    var author: String?, series: String?, category: String?
    var query: Query { Query(category: category, author: author, series: series) }
}

private struct BookMenu: ViewModifier {
    let book: Book
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: Downloads
    func body(content: Content) -> some View {
        content.contextMenu {
            Button { model.reading = book } label: { Label(book.progress ?? 0 > 0 ? "Continuar" : "Leer", systemImage: "book") }
            if downloads.has(book.id) {
                Button(role: .destructive) { downloads.remove(book.id) } label: { Label("Quitar descarga", systemImage: "trash") }
            } else {
                Button { Task { try? await downloads.keep(book) } } label: { Label("Descargar", systemImage: "arrow.down.circle") }
            }
            Button { Task { await model.mark(book, done: book.finished != true) } } label: {
                Label(book.finished == true ? "Marcar como no leído" : "Marcar como terminado", systemImage: book.finished == true ? "arrow.uturn.backward" : "checkmark")
            }
        }
    }
}
