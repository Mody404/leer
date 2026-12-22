import LeerCore
import SwiftUI

/// What this person likes to read, and what to read next because of it.
struct ProfileView: View {
    @EnvironmentObject private var model: AppModel
    @State private var profile: ReaderProfile?
    @State private var chosen: [Suggestion] = []
    @State private var different: [Suggestion] = []
    @State private var picking = true
    @State private var problem = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if let p = profile { content(p) } else if !problem.isEmpty {
                    Blank(icon: "wifi.slash", title: "No se ha podido cargar tu perfil", text: problem) { Button("Reintentar") { Task { await load() } }.buttonStyle(Filled(secondary: true)).padding(.top, 6) }
                } else { VStack(spacing: 14) { Ghost(height: 130); Ghost(height: 220) }.accessibilityElement(children: .ignore).accessibilityLabel("Cargando") }
            }
            .frame(maxWidth: 620).padding(.horizontal, 20).padding(.bottom, 24).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .navigationTitle("Tu perfil de lector")
        .refreshable { await load() }
        .whenBack(!problem.isEmpty) { await load() }
        .task(id: model.changes) { await load() }
    }

    @ViewBuilder private func content(_ p: ReaderProfile) -> some View {
        if p.authors.isEmpty && p.genres.isEmpty {
            Blank(icon: "person.text.rectangle", title: "Aún no te conozco", text: "Lee un poco o toca «Me gusta» en algún libro, y aquí verás tus gustos.")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(title(p.kind)).font(.title(size: 28)).fixedSize(horizontal: false, vertical: true)
                Text(explained(p.kind)).font(.subheadline).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
            }.card()
        }
        likings("Géneros", Array(p.genres.prefix(5)))
        likings("Autores", Array(p.authors.prefix(5)))
        if picking && chosen.isEmpty { Ghost(height: 220).accessibilityLabel("Buscando libros para ti") }
        row("Elegidos para ti", chosen)
        row("Para cambiar un poco", different)
    }

    private func title(_ k: ReaderProfile.Kind?) -> String {
        switch k {
        case .series: return "Lo tuyo son las series"
        case .author(let a): return "Fiel a \(a)"
        case .genre(let g): return "Lo tuyo: \(g)"
        case .explorer: return "Siempre con alguien nuevo"
        case .varied: return "Lees de todo un poco"
        case nil: return "Empezando a conocerte"
        }
    }
    private func explained(_ k: ReaderProfile.Kind?) -> String {
        switch k {
        case .series: return "Más de la mitad de tus libros son de una serie."
        case .author: return "Vuelves una y otra vez a sus libros."
        case .genre: return "Es el género de la mayoría de tus libros."
        case .explorer: return "Casi nunca repites autor."
        case .varied: return "Repartes tus lecturas entre varios autores."
        case nil: return "Con unos pocos libros más podré decirte qué tipo de lector eres."
        }
    }

    @ViewBuilder private func likings(_ name: String, _ list: [ReaderProfile.Liking]) -> some View {
        if let most = list.first?.books {
            VStack(alignment: .leading, spacing: 12) {
                Text(name).font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(list) { l in
                    VStack(spacing: 6) {
                        HStack { Text(l.name); Spacer(); Text(l.books == 1 ? "1 libro" : "\(l.books) libros").foregroundStyle(Color.quiet) }.font(.subheadline)
                        Meter(value: Double(l.books) / Double(most))
                    }.accessibilityElement(children: .combine)
                }
            }.card()
        }
    }
    @ViewBuilder private func row(_ name: String, _ list: [Suggestion]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(name).font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(list) { s in NavigationLink(value: s.book) { BookLine(book: s.book, detail: s.reason).contentShape(Rectangle()) }.buttonStyle(.plain).bookMenu(s.book) }
            }.card()
        }
    }

    private func load() async {
        guard let api = model.api, let store = model.store else { return }
        let day = Day.today(), tastes = await store.tastes(), hidden = await store.hiddenSuggestions()
        do {
            let h = try await api.history(day: day)
            guard !Task.isCancelled else { return }
            profile = ReaderProfile(finished: h.finished, reading: h.reading, tastes: tastes); problem = ""
            async let mine = api.suggestions(from: h, day: day, hidden: hidden, tastes: tastes)
            async let others = Suggestions.different(from: h, tastes: tastes, hidden: hidden, day: day) { try await api.books($0, page: $1) }
            let found = (await mine, await others)
            guard !Task.isCancelled else { return }
            // One in both places would be the same book twice.
            chosen = Array(found.0.prefix(8)); different = found.1.filter { s in !chosen.contains { $0.id == s.id } }; picking = false
        } catch { if !Task.isCancelled, profile == nil { problem = model.message(error) } }
    }
}
