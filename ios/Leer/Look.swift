import LeerCore
import SwiftUI

extension Color {
    static let page = Color("Fondo"), surface = Color("Superficie"), ink = Color("Tinta"), quiet = Color("Apagado"), soft = Color("Suave"),
               leaf = Color("Acento"), onInk = Color("SobreTinta")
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
                    Text(book.title).font(.system(size: max(8, width / 8), weight: .medium, design: .serif))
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
    func card() -> some View { padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.surface, in: RoundedRectangle(cornerRadius: 18)) }
}

/// All the books by an author, in a series or in a category.
struct Shelf: Hashable {
    var title: String
    var author: String?, series: String?, category: String?
    var query: Query { Query(category: category, author: author, series: series) }
}
