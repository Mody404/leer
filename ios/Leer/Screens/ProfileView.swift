import LeerCore
import SwiftUI

/// What this person likes to read, and what to read next because of it.
struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    @State private var profile: ReaderProfile?
    @State private var chosen: [Suggestion] = []
    @State private var different: [Suggestion] = []
    @State private var picking = true
    @State private var change: TasteChange?
    @State private var picture: Image?
    @State private var problem = ""
    /// What had changed when it was last worked out: it takes some thirty questions.
    @State private var seen = -1

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let p = profile { content(p) } else if !problem.isEmpty {
                    Blank(icon: "wifi.slash", title: tr("No se ha podido cargar tu perfil"), text: problem) { Button(tr("Reintentar")) { Task { await load() } }.buttonStyle(.second).padding(.top, 6) }
                } else { VStack(spacing: 14) { Ghost(height: 130); Ghost(height: 220) }.accessibilityElement(children: .ignore).accessibilityLabel(tr("Cargando")) }
            }
            .frame(maxWidth: 1100).padding(.horizontal, 20).padding(.bottom, 24).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .navigationTitle(tr("Tu perfil de lector"))
        .toolbar { if let picture { ShareLink(item: picture, preview: SharePreview(tr("Tu perfil de lector"), image: picture)) { Image(systemName: "square.and.arrow.up") }.accessibilityLabel(tr("Compartir tu perfil")) } }
        .refreshable { await load() }
        .whenBack(!problem.isEmpty) { await load() }
        .task(id: model.changes) { if seen != model.changes { await load() } }
    }

    @ViewBuilder private func content(_ p: ReaderProfile) -> some View {
        if p.authors.isEmpty && p.genres.isEmpty {
            Blank(icon: "person.text.rectangle", title: tr("Aún no te conozco"), text: tr("Lee un poco o toca «Me gusta» en algún libro, y aquí verás tus gustos."))
        } else {
            Painted(tone: Color(rgb: 0x55604B), scene: .hills) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(title(p.kind)).font(.title(size: 32)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                    Text(explained(p.kind)).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                }.padding(22).padding(.bottom, 30).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        Beside(even: true) {
            likings(tr("Géneros"), Array(p.genres.prefix(5)))
            likings(tr("Autores"), Array(p.authors.prefix(5)))
        }
        if let change { moved(change) }
        if picking && chosen.isEmpty { Ghost(height: 220).accessibilityHidden(false).accessibilityLabel(tr("Buscando libros para ti")) }
        if !problem.isEmpty { Trouble(text: problem) { await load() } }
        Beside(even: true) {
            row(tr("Elegidos para ti"), chosen)
            row(tr("Para cambiar un poco"), different)
        }
    }

    private func title(_ k: ReaderProfile.Kind?) -> String {
        switch k {
        case .series: return tr("Lo tuyo son las series")
        case .author(let a): return tr("Fiel a \(a)")
        case .genre(let g): return tr("Lo tuyo: \(g)")
        case .explorer: return tr("Siempre con alguien nuevo")
        case .varied: return tr("Lees de todo un poco")
        case nil: return tr("Empezando a conocerte")
        }
    }
    private func explained(_ k: ReaderProfile.Kind?) -> String {
        switch k {
        case .series: return tr("Más de la mitad de tus libros son de una serie.")
        case .author: return tr("Vuelves una y otra vez a sus libros.")
        case .genre: return tr("Es el género de la mayoría de tus libros.")
        case .explorer: return tr("Casi nunca repites autor.")
        case .varied: return tr("Repartes tus lecturas entre varios autores.")
        case nil: return tr("Con unos pocos libros más podré decirte qué tipo de lector eres.")
        }
    }

    @ViewBuilder private func likings(_ name: String, _ list: [ReaderProfile.Liking]) -> some View {
        if let most = list.first?.books {
            VStack(alignment: .leading, spacing: 12) {
                Text(name).font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(list) { l in
                    VStack(spacing: 6) {
                        HStack(alignment: .firstTextBaseline) { Text(l.name); Spacer(minLength: 12); Text(l.books == 1 ? tr("1 libro") : tr("\(l.books) libros")).foregroundStyle(Color.quiet) }.font(.subheadline)
                        Meter(value: Double(l.books) / Double(most))
                    }.accessibilityElement(children: .combine)
                }
            }.card(tall: true)
        }
    }
    @ViewBuilder private func row(_ name: String, _ list: [Suggestion]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(name).font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(list) { s in NavigationLink(value: s.book) { BookLine(book: s.book, detail: s.reason).contentShape(Rectangle()) }.buttonStyle(.row).bookMenu(s.book) }
            }.card(tall: true)
        }
    }

    private func moved(_ c: TasteChange) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(tr("Cómo cambian tus gustos")).font(.headline).accessibilityAddTraits(.isHeader)
                Text(tr("Los últimos tres meses frente a los tres anteriores")).font(.footnote).foregroundStyle(Color.quiet)
            }
            ForEach(c.growing) { m in move(m, "arrow.up.right", tr("Lees más")) }
            ForEach(c.fading) { m in move(m, "arrow.down.right", tr("Lees menos")) }
        }.card()
    }
    private func move(_ m: TasteChange.Move, _ icon: String, _ way: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(m.now > m.before ? Color.leaf : Color.quiet).frame(width: 22).accessibilityLabel(way)
            Text(m.name)
            Spacer()
            Text(tr("del \(Format.percent(m.before)) al \(Format.percent(m.now))")).foregroundStyle(Color.quiet).monospacedDigit()
        }.font(.subheadline).accessibilityElement(children: .combine)
    }

    /// Six months of recaps, in two halves.
    private func compare(_ api: API) async {
        let months = await withTaskGroup(of: (Int, [Recap.Amount]).self) { g in
            for n in 0..<6 { g.addTask { (n, (try? await api.recap(.month, date: Day.shift(.month, Day.today(), -n)))?.topCategories ?? []) } }
            var out = [[Recap.Amount]](repeating: [], count: 6)
            for await (n, l) in g { out[n] = l }
            return out
        }
        if !Task.isCancelled { change = TasteChange(before: Array(months[3...]), now: Array(months[..<3])) }
    }
    private func draw(_ p: ReaderProfile, _ h: History) async {
        guard !(p.authors.isEmpty && p.genres.isEmpty) else { picture = nil; return }
        var lines: [String] = [explained(p.kind)]
        if !p.genres.isEmpty { lines.append(p.genres.prefix(3).map(\.name).joined(separator: ", ")) }
        if !p.authors.isEmpty { lines.append(p.authors.prefix(3).map(\.name).joined(separator: ", ")) }
        picture = await RecapPicture.make(title: title(p.kind), lines: lines, books: Array((h.finished + h.reading).prefix(8)))
    }

    private func load() async {
        guard let api = model.api, let store = model.store else { return }
        let changes = model.changes, day = Day.today(), tastes = await store.tastes(), hidden = await store.hiddenSuggestions()
        do {
            let h = try await api.history(day: day)
            guard !Task.isCancelled else { return }
            seen = -1
            profile = ReaderProfile(finished: h.finished, reading: h.reading, tastes: tastes); problem = ""
            async let compared: Void = compare(api)
            if let p = profile { await draw(p, h) }
            await compared
            async let mine = api.suggestions(from: h, day: day, hidden: hidden, tastes: tastes)
            async let others = Suggestions.different(from: h, tastes: tastes, hidden: hidden, day: day) { try await api.books($0, page: $1) }
            let found = (await mine, await others)
            guard !Task.isCancelled else { return }
            // One in both places would be the same book twice.
            chosen = Array(found.0.prefix(8)); different = found.1.filter { s in !chosen.contains { $0.id == s.id } }; picking = false
            seen = changes
        } catch {
            guard !Task.isCancelled else { return }
            // Without this the place of the books to come would be waiting for ever.
            picking = false; problem = model.message(error)
        }
    }
}
