import LeerCore
import SwiftUI

/// Everything underlined on this device, book by book.
struct NotebookView: View {
    @EnvironmentObject private var model: AppModel
    @State private var groups: [Entry] = []
    @State private var typed = ""
    @State private var ready = false
    @State private var color: HighlightColor?
    @State private var style: HighlightStyle?
    @State private var file: URL?
    @AppStorage("cuaderno-orden") private var order = Order.recent
    private struct Entry: Identifiable, Sendable { var book: Book; var marks: [Mark]; var named = true; var id: String { book.id } }
    enum Order: String, CaseIterable, Sendable { case recent, place, title
        var name: String { ["recent": tr("Los últimos primero"), "place": tr("En el orden en que se subrayaron"), "title": tr("Por título del libro")][rawValue]! }
    }

    /// What passes the filters, worked out away from the screen: the style of each one is written inside its place, and reading it takes its time.
    @State private var shown: [Entry] = []
    @State private var usedStyles: [HighlightStyle] = []
    @State private var sifted = false
    /// Goes up when the highlights or their books have changed.
    @State private var version = 0

    private var wanted: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }
    private struct Sieve: Equatable, Sendable { var wanted: String; var color: HighlightColor?; var style: HighlightStyle?; var order: Order; var version: Int }
    private var sieve: Sieve { Sieve(wanted: wanted, color: color, style: style, order: order, version: version) }
    nonisolated private static func sift(_ groups: [Entry], _ s: Sieve) -> (shown: [Entry], styles: [HighlightStyle]) {
        var used: Set<HighlightStyle> = []
        let some: [Entry] = groups.compactMap { g in
            let m = g.marks.filter { m in
                let how = m.style
                used.insert(how)
                if let c = s.color, m.color != c { return false }
                if let w = s.style, how != w { return false }
                return s.wanted.isEmpty || "\(m.text ?? "") \(m.note ?? "")".localizedStandardContains(s.wanted)
            }
            return m.isEmpty ? nil : Entry(book: g.book, marks: s.order == .recent ? m.reversed() : m, named: g.named)
        }
        let list = s.order == .title ? some.sorted { $0.book.title.localizedStandardCompare($1.book.title) == .orderedAscending } : some
        return (list, HighlightStyle.allCases.filter { used.contains($0) })
    }
    private func sift(_ s: Sieve) async {
        // Not at every letter.
        if sifted, !s.wanted.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        if Task.isCancelled { return }
        let all = groups
        let found = await Task.detached(priority: .userInitiated) { Self.sift(all, s) }.value
        guard !Task.isCancelled, s == sieve else { return }
        shown = found.shown; usedStyles = found.styles; sifted = ready
    }

    var body: some View {
        List {
            Section { NavigationLink(value: Room.words) { Label(tr("Mis palabras"), systemImage: "character.book.closed").foregroundStyle(Color.ink) } }.listRowBackground(Color.surface)
            // In a section of their own: in the same one they were stuck to the row above.
            if !groups.isEmpty { Section { filters.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden) } }
            if !ready { Section { ForEach(0..<6, id: \.self) { _ in Ghost(height: 56).padding(.vertical, 4) } }.listRowBackground(Color.surface) }
            ForEach(shown) { g in section(g) }
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .overlay {
            if ready && groups.isEmpty { Blank(icon: "highlighter", title: tr("Aún no has subrayado nada"), text: tr("Mantén el dedo sobre el texto de un libro y elige Subrayar.")).allowsHitTesting(false) }
            else if sifted && shown.isEmpty { Blank(icon: "magnifyingglass", title: wanted.isEmpty ? tr("Nada con esos filtros") : tr("Nada con «\(wanted)»")).allowsHitTesting(false) }
        }
        .searchable(text: $typed, prompt: tr("Buscar en tus subrayados"))
        .navigationTitle(tr("Tus subrayados"))
        .toolbar {
            if !groups.isEmpty {
                Menu {
                    Picker(tr("Orden"), selection: $order) { ForEach(Order.allCases, id: \.self) { Text($0.name).tag($0) } }
                    if let file { ShareLink(item: file) { Label(tr("Exportar todo"), systemImage: "square.and.arrow.up") } }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(tr("Ordenar y exportar"))
            }
        }
        // The titles that could not be had without connection.
        .whenBack(groups.contains { !$0.named }) { await load() }
        .task(id: model.changes) { await load() }
        .task(id: sieve) { await sift(sieve) }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(HighlightColor.allCases, id: \.self) { c in
                    let on = color == c
                    Button { color = on ? nil : c; Haptic.tap() } label: {
                        Circle().fill(Color(rgb: c.rgb)).frame(width: 26, height: 26)
                            .overlay { if on { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(Color(rgb: Tone.over(c.rgb))) } }
                            .padding(4).overlay(Circle().strokeBorder(on ? Color.ink : Color.clear, lineWidth: 2))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(tr("Solo en \(c.rawValue)")).accessibilityAddTraits(on ? .isSelected : [])
                }
                if usedStyles.count > 1 || style != nil {
                    if let style { Chip(text: style.name, removes: true) { self.style = nil } }
                    else {
                        Menu { ForEach(usedStyles, id: \.self) { s in Button(s.name) { style = s } } } label: { ChipLabel(text: tr("Estilo"), icon: "chevron.down") }.accessibilityLabel(tr("Filtrar por estilo"))
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func section(_ g: Entry) -> some View {
        Section {
            ForEach(g.marks) { m in
                Button { open(g, m) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Highlighted(text: m.text ?? "", color: m.color ?? .amarillo, style: m.style).font(.system(.callout, design: .serif)).foregroundStyle(Color.ink).lineLimit(8).multilineTextAlignment(.leading)
                        if let n = m.note, !n.isEmpty { Text(n).font(.footnote).foregroundStyle(Color.quiet).multilineTextAlignment(.leading) }
                    }
                    .padding(.vertical, 4).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityHint(tr("Abre el libro por aquí"))
                .contextMenu {
                    Button { open(g, m) } label: { Label(tr("Abrir el libro por aquí"), systemImage: "book") }
                    Button { UIPasteboard.general.string = m.text; Haptic.tap() } label: { Label(tr("Copiar"), systemImage: "doc.on.doc") }
                    if let t = m.text { ShareLink(item: "«\(t)»\n\(([g.book.title] + g.book.authors).joined(separator: ", "))") { Label(tr("Compartir"), systemImage: "square.and.arrow.up") } }
                }
            }
        } header: {
            HStack {
                NavigationLink(value: g.book) { Text(g.book.title).font(.headline).foregroundStyle(Color.ink) }
                Spacer()
                ShareLink(item: Format.notes(title: g.book.title, authors: g.book.authors, marks: g.marks)) { Image(systemName: "square.and.arrow.up").frame(width: 44, height: 32) }.accessibilityLabel(tr("Compartir los de \(g.book.title)"))
            }.textCase(nil)
        }
        .listRowBackground(Color.surface)
    }

    /// One whose title is not known yet would be remembered by what stands in for it.
    private func open(_ g: Entry, _ m: Mark) {
        if g.named { model.read(g.book, at: m.location); return }
        Task {
            if let b = await model.book(g.id) { model.read(b, at: m.location) } else { model.say(tr("Hace falta conexión para abrir este libro")) }
        }
    }

    private func load() async {
        let all = await model.store?.highlights() ?? []
        var order: [String] = [], byBook: [String: [Mark]] = [:]
        for m in all { if byBook[m.bookId] == nil { order.append(m.bookId) }; byBook[m.bookId, default: []].append(m) }
        // The marks at once; the names that are not on the device, as they arrive.
        let before = groups
        var out: [Entry] = [], unnamed: [String] = []
        for id in order {
            let book = model.localBook(id) ?? before.first { $0.id == id && $0.named }?.book
            if book == nil { unnamed.append(id) }
            out.append(Entry(book: book ?? Book(id: id, title: tr("Buscando el título…")), marks: (byBook[id] ?? []).reversed(), named: book != nil))
        }
        groups = out; ready = true; version += 1
        await withTaskGroup(of: Void.self) { group in
            for id in unnamed { group.addTask { await name(id) } }
        }
        if Task.isCancelled { return }
        version += 1 // some have their name now
        let whole = groups
        file = await Task.detached(priority: .utility) { Self.export(whole) }.value
    }
    private func name(_ id: String) async {
        let book = await model.book(id)
        if Task.isCancelled { return }
        if let i = groups.firstIndex(where: { $0.id == id }) { groups[i].book = book ?? Book(id: id, title: tr("Libro sin conexión")); groups[i].named = book != nil }
    }

    nonisolated private static func export(_ all: [Entry]) -> URL? {
        guard !all.isEmpty else { return nil }
        let text = all.map { Format.markdown(title: $0.book.title, authors: $0.book.authors, marks: $0.marks) }.joined(separator: "\n\n")
        let to = FileManager.default.temporaryDirectory.appendingPathComponent(tr("Subrayados.md"))
        do { try Data(text.utf8).write(to: to, options: .atomic) } catch { return nil }
        return to
    }
}
