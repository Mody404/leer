import LeerCore
import SwiftUI

/// What the free catalogues said of each book, kept for a while so as not to ask again.
actor FactsBook {
    static let shared = FactsBook()
    static let key = "datos-internet"
    private let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("datos-libros", isDirectory: true)
    private var known: [String: Facts] = [:]
    private var asking: [String: Task<Facts, Never>] = [:]

    func facts(for book: Book) async -> Facts {
        // By what it says rather than by its number, which another server may give to another book.
        let key = Self.name(book)
        let file = folder.appendingPathComponent(key)
        let old = known[key] ?? (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Facts.self, from: $0) }
        if let old, old.isFresh() { known[key] = old; return old }
        if let t = asking[key] { return await t.value }
        let t = Task { await Facts.find(book) }
        asking[key] = t
        var new = await t.value
        asking[key] = nil
        // With no connection, better what was known.
        if let old, !new.whole, new.isEmpty { new = old; known[key] = old; return new }
        known[key] = new
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(new).write(to: file, options: .atomic)
        return new
    }
    private static func name(_ b: Book) -> String {
        let h = ("\(b.title)|\(b.authors.joined(separator: "|"))").utf8.reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        return String(h, radix: 16)
    }
}

/// What kind of book each one has turned out to be, for libraries kept in folders that do not say.
actor Learned {
    static let shared = Learned()
    private struct Entry: Codable { var book: Book; var kinds: Set<Genre> }
    private let file = AppModel.folder.appendingPathComponent("generos-aprendidos.json")
    private var all: [String: Entry]?
    private func read() -> [String: Entry] {
        if let all { return all }
        let r = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        all = r
        return r
    }
    func note(_ b: Book, _ kinds: Set<Genre>) {
        // The folder already says it.
        guard Genre.of(b.category).isEmpty else { return }
        var now = read()
        guard now[b.id]?.kinds != kinds else { return }
        now[b.id] = Entry(book: b, kinds: kinds); all = now
        try? JSONEncoder().encode(now).write(to: file, options: .atomic)
    }
    func kinds(_ id: String) -> Set<Genre> { read()[id]?.kinds ?? [] }
    func books(_ g: Genre) -> [Book] { read().values.filter { $0.kinds.contains(g) }.map(\.book).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
    func counts() -> [Genre: Int] { read().values.reduce(into: [:]) { t, e in for g in e.kinds { t[g, default: 0] += 1 } } }
    /// Another server gives the same numbers to other books.
    func forget() { all = [:]; try? FileManager.default.removeItem(at: file) }
}

/// Like it or not. The one chosen is filled, and touching it again takes it back.
struct ThumbButtons: View {
    let book: Book
    @EnvironmentObject private var model: AppModel
    @Environment(\.onSurface) private var onSurface
    @State private var taps = [true: 0, false: 0]
    var body: some View {
        HStack(spacing: 0) {
            thumb(true)
            Rectangle().fill(Color.quiet.opacity(0.25)).frame(width: 1, height: 20)
            thumb(false)
        }
        .background(onSurface ? Color.soft : Color.surface, in: Corners.pill)
    }
    private func thumb(_ up: Bool) -> some View {
        let on = model.thumbs[book.id] == up
        let icon = up ? "hand.thumbsup" : "hand.thumbsdown"
        return Button { taps[up, default: 0] += 1; model.like(book, up) } label: {
            Label { Text(up ? tr("Me gusta") : tr("No me gusta")) } icon: { Image(systemName: on ? icon + ".fill" : icon).morphs().hop(on: taps[up] ?? 0) }
                .font(.subheadline.weight(on ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
                .foregroundStyle(on ? Color.leaf : Color.quiet).padding(.horizontal, 16).frame(minHeight: 44).contentShape(Rectangle())
                .springs(on: on, Motion.touch)
        }
        .buttonStyle(Pressed()).accessibilityAddTraits(on ? .isSelected : [])
    }
}
struct ThumbMenu: View {
    let book: Book
    @EnvironmentObject private var model: AppModel
    var body: some View {
        let now = model.thumbs[book.id]
        Button { model.like(book, true) } label: { Label(now == true ? tr("Quitar «Me gusta»") : tr("Me gusta"), systemImage: now == true ? "hand.thumbsup.fill" : "hand.thumbsup") }
        Button { model.like(book, false) } label: { Label(now == false ? tr("Quitar «No me gusta»") : tr("No me gusta"), systemImage: now == false ? "hand.thumbsdown.fill" : "hand.thumbsdown") }
    }
}

/// How other readers rate it, each place with its name.
struct ScoresRow: View {
    let scores: [Score]
    @Environment(\.openURL) private var openURL
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 28) { ForEach(scores, id: \.source) { one($0) } }
            VStack(spacing: 14) { ForEach(scores, id: \.source) { one($0) } }
        }
    }
    private func one(_ s: Score) -> some View {
        let n = s.stars.formatted(.number.precision(.fractionLength(1)).locale(Language.locale)), votes = s.votes.formatted(.number.locale(Language.locale))
        return Button { if let u = s.link.flatMap(URL.init(string:)) { openURL(u) } } label: {
            VStack(spacing: 2) {
                HStack(spacing: 5) { Text(n).font(.title3.weight(.semibold)).foregroundStyle(Color.ink); Image(systemName: "star.fill").font(.footnote).foregroundStyle(Color.leaf) }
                Text(s.votes == 1 ? tr("\(s.source), 1 voto") : tr("\(s.source), \(votes) votos")).font(.caption).foregroundStyle(Color.quiet)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(s.link == nil)
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityLabel(s.votes == 1 ? tr("\(n) de 5 en \(s.source), 1 voto") : tr("\(n) de 5 en \(s.source), \(votes) votos"))
    }
}

/// A long text, folded until asked for.
private struct Folded: View {
    let text: String
    let lines: Int
    @State private var open = false
    private var long: Bool { text.count > lines * 45 || text.filter { $0 == "\n" }.count >= lines }
    var body: some View {
        Text(text).font(.system(.body, design: .serif)).lineSpacing(4).lineLimit(open || !long ? nil : lines).textSelection(.enabled)
        if long { Button(open ? tr("Ver menos") : tr("Ver más")) { withAnimation(.easeOut(duration: 0.2)) { open.toggle() } }.buttonStyle(.quiet) }
    }
}

struct SummaryCard: View {
    let text: String
    let source: String?
    let link: String?
    let genres: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Resumen")).font(.headline).accessibilityAddTraits(.isHeader)
            Folded(text: text, lines: 9)
            if !genres.isEmpty { Text(genres.prefix(3).joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet) }
            if let source { Origin(name: source, link: link) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
    }
}
struct ExtractCard: View {
    let title: String
    let extract: Extract
    /// Whether to show who it is.
    var portrait = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                if let u = extract.image.flatMap(URL.init(string:)), portrait {
                    AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { Color.soft }
                        .frame(width: 56, height: 56).clipShape(Circle()).accessibilityHidden(true)
                }
                Text(title).font(.headline)
            }
            Folded(text: extract.text, lines: 5)
            Origin(name: "Wikipedia (CC BY-SA)", link: extract.link)
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
    }
}
private struct Origin: View {
    let name: String
    let link: String?
    var body: some View {
        if let u = link.flatMap(URL.init(string:)) { Link(tr("De \(name)"), destination: u).font(.footnote).foregroundStyle(Color.quiet).underline().frame(minHeight: 32) }
        else { Text(tr("De \(name)")).font(.footnote).foregroundStyle(Color.quiet) }
    }
}
