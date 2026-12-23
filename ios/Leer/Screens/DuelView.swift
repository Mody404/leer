import LeerCore
import SwiftUI

/// To make up one's mind: two covers at a time, and the one that is left at the end is the next to read.
struct DuelView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var letters
    @State private var duel: Duel?
    @State private var problem = ""
    @State private var few = false
    @State private var turn = 0
    /// The turn the duel on screen belongs to.
    @State private var playing = -1
    /// The one just preferred, for the moment it takes to change the other.
    @State private var picked: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                if let d = duel {
                    if let w = d.winner { end(d, w) } else if let other = d.right { round(d, other) }
                } else if !problem.isEmpty {
                    Blank(icon: "wifi.slash", title: tr("No se han podido traer libros"), text: problem) { Button(tr("Reintentar")) { Task { await start() } }.buttonStyle(Filled(secondary: true)).padding(.top, 6) }
                } else if few {
                    Blank(icon: "books.vertical", title: tr("Faltan libros para un duelo"), text: tr("Guarda alguno en Quiero leer y vuelve."))
                } else { Ghost(height: 320).accessibilityLabel(tr("Buscando libros para ti")) }
            }
            .frame(maxWidth: 620).padding(20).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .navigationTitle(tr("Duelo de libros")).navigationBarTitleDisplayMode(.inline)
        // Coming back from the page of a book is not another duel.
        .task(id: turn) { if duel == nil || playing != turn { await start() } }
        .whenBack(!problem.isEmpty) { await start() }
    }

    private func round(_ d: Duel, _ other: Book) -> some View {
        let layout: AnyLayout = letters.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 24)) : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
        return VStack(spacing: 22) {
            VStack(spacing: 8) {
                Text(tr("¿Cuál leerías antes?")).font(.title(.title2)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                Text(tr("\(d.round) de \(d.rounds)")).font(.footnote).foregroundStyle(Color.quiet).rolls(on: d.round)
                Meter(value: Double(d.round - 1) / Double(d.rounds)).frame(width: 160).accessibilityHidden(true)
            }
            layout { side(d.left); side(other) }
        }
    }
    private func side(_ b: Book) -> some View {
        Button { choose(b) } label: {
            VStack(spacing: 10) {
                Cover(book: b, width: 150)
                Text(b.title).font(.callout.weight(.medium)).foregroundStyle(Color.ink).lineLimit(3)
                Text(b.authors.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet).lineLimit(2)
            }
            .multilineTextAlignment(.center).frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(Pressed())
        .scaleEffect(!still && picked == b.id ? 1.04 : 1).opacity(picked == nil || picked == b.id ? 1 : 0.2)
        .id(b.id).transition(.opacity)
        .contextMenu { Button { model.go(b, in: .discover) } label: { Label(tr("Ver la ficha"), systemImage: "info.circle") } }
        .accessibilityAction(named: Text(tr("Ver la ficha"))) { model.go(b, in: .discover) }
    }

    private func end(_ d: Duel, _ w: Book) -> some View {
        VStack(spacing: 18) {
            VStack(spacing: 12) {
                Text(tr("Tu próxima lectura")).font(.subheadline).foregroundStyle(Color.quiet)
                NavigationLink(value: w) { Cover(book: w, width: 170) }.buttonStyle(Pressed())
                Text(w.title).font(.title(.title2)).foregroundStyle(Color.ink)
                if !w.authors.isEmpty { Text(w.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.quiet) }
            }
            .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button { model.read(w) } label: { Label(tr("Leer"), systemImage: "book.fill").frame(maxWidth: .infinity) }.buttonStyle(Filled())
                Button { model.wish(w, true) } label: { Label(tr("Quiero leer"), systemImage: "bookmark").frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true)).disabled(model.wished.contains { $0.id == w.id })
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Los demás, por orden")).font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(Array(d.ranking.dropFirst())) { b in NavigationLink(value: b) { BookLine(book: b).contentShape(Rectangle()) }.buttonStyle(.plain).bookMenu(b) }
            }.card()
            Button(tr("Otro duelo")) { turn += 1 }.buttonStyle(Filled(secondary: true))
        }
    }

    private func choose(_ b: Book) {
        guard picked == nil else { return }
        Haptic.tap()
        withAnimation(still ? nil : Motion.touch) { picked = b.id }
        Task {
            if !still { try? await Task.sleep(for: .milliseconds(260)) }
            withAnimation(still ? nil : .easeOut(duration: 0.25)) { duel?.choose(b.id); picked = nil }
        }
    }

    /// Eight: those saved to read, and suggestions to make up the number.
    private func start() async {
        guard let api = model.api, let store = model.store else { return }
        duel = nil; problem = ""; few = false; picked = nil
        var all: [Book] = Array(model.wished.filter { $0.finished != true }.shuffled().prefix(8))
        if all.count < 8 {
            let day = "\(Day.today())-\(turn)", tastes = await store.tastes(), hidden = await store.hiddenSuggestions()
            do { all += try await api.suggestions(day: day, hidden: hidden, tastes: tastes).map(\.book).filter { b in !all.contains { $0.id == b.id } }.prefix(8 - all.count) }
            // With enough of the saved ones it can be played all the same.
            catch { if all.count < 2 { if !Task.isCancelled { problem = model.message(error) }; return } }
        }
        // In a small library, or one much read, there may be few suggestions: any other not begun will do.
        if all.count < 8 {
            var q = LeerCore.Query(); q.status = .notStarted
            let more = (try? await api.books(q, page: 0))?.items ?? []
            all += more.filter { b in !all.contains { $0.id == b.id } }.shuffled().prefix(8 - all.count)
        }
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) { duel = Duel(all) }
        playing = turn
        few = duel == nil
    }
}
