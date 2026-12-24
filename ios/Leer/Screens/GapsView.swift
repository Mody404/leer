import LeerCore
import SwiftUI

/// The series with volumes missing in between, to ask for them.
struct GapsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var typed = ""
    @State private var items: [SeriesGap] = []
    @State private var total: Int?
    @State private var page = 0
    @State private var loading = false
    @State private var problem = ""
    @State private var unsupported = false
    /// What the list shows was asked with. Coming back from a series does not ask again, nor take the person to the top.
    @State private var got: String?
    @StateObject private var asked = Asked()

    var body: some View {
        PageList {
            if unsupported { Blank(icon: "square.stack", title: tr("Tu servidor aún no sabe buscar esto"), text: tr("Hay que actualizarlo.")).listRowBackground(Color.clear) } else {
                if !problem.isEmpty { Trouble(text: problem) { await load(0) } }
                Section {
                    ForEach(items) { g in
                        row(g).onAppear { if g.id == items.last?.id, items.count < total ?? 0, !loading { Task { await load(page + 1) } } }
                    }
                } header: { if let total, total > 0 { Text(total == 1 ? tr("1 serie") : tr("\(total.written) series")).textCase(nil) } }
                if loading || total == nil && problem.isEmpty { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
            }
        }
        .overlay { if total == 0, problem.isEmpty { Blank(icon: "checkmark.circle", title: typed.isEmpty ? tr("No falta ninguno") : tr("No hay ninguno")) } }
        .searchable(text: $typed, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Serie o autor")).autocorrectionDisabled()
        .navigationTitle(tr("Series incompletas")).navigationBarTitleDisplayMode(.inline)
        .task { await asked.load(model) }
        .task(id: typed) {
            if got == typed, problem.isEmpty { loading = false; return }
            if total != nil { try? await Task.sleep(for: .milliseconds(300)) }
            if !Task.isCancelled { await load(0) }
        }
        .refreshable { await asked.load(model); await load(0) }
    }

    private func row(_ g: SeriesGap) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: SeriesRoom(name: g.name)) {
                HStack(spacing: 14) {
                    if let b = g.book { Cover(book: b, width: 44) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(g.name).font(.callout.weight(.medium)).lineLimit(2)
                        Text(g.authors.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1)
                        Text(g.have.count == 1 ? tr("Hay 1 tomo") : tr("Hay \(g.have.count) tomos")).font(.footnote).foregroundStyle(Color.quiet)
                    }
                }
            }
            Wanting(gap: g, asked: asked)
        }.padding(.vertical, 4)
    }
    private func load(_ next: Int) async {
        guard let api = model.api else { return }
        let what = typed, text = what.trimmingCharacters(in: .whitespacesAndNewlines)
        loading = true; defer { if !Task.isCancelled { loading = false } }
        do {
            let r = try await api.gaps(text, page: next)
            guard !Task.isCancelled, text == typed.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            let known = next == 0 ? [] : Set(items.map(\.id))
            items = (next == 0 ? [] : items) + r.items.filter { !known.contains($0.id) }
            total = r.total; page = next; problem = ""; unsupported = false; got = what
        } catch let e as APIError where e.status == 404 { unsupported = true; total = nil } catch { if !Task.isCancelled { problem = model.message(error); if total == nil { total = 0 } } }
    }
}

/// What this person has already asked for.
@MainActor final class Asked: ObservableObject {
    @Published private(set) var mine: [BookRequest] = []
    @Published private(set) var going: Set<String> = []
    func load(_ model: AppModel) async { if let all = try? await model.api?.requests() { mine = all } }
    func has(_ r: BookRequest) -> Bool { mine.contains { $0.isSame(as: r) } }
    func ask(_ r: BookRequest, _ model: AppModel) {
        guard !has(r), going.insert(r.title).inserted else { return }
        Haptic.tap()
        Task {
            do { if let done = try await model.api?.ask(r) { mine.append(done); Haptic.done(); model.say(tr("Pedido. Te avisaremos cuando llegue")) } } catch { model.say(model.message(error)) }
            going.remove(r.title)
        }
    }
}

/// One button for each volume that is missing.
private struct Wanting: View {
    let gap: SeriesGap
    @ObservedObject var asked: Asked
    @EnvironmentObject private var model: AppModel
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(gap.missing, id: \.self) { n in
                let r = gap.request(n), done = asked.has(r)
                Button { asked.ask(r, model) } label: {
                    Label(done ? tr("Tomo \(n) pedido") : tr("Pedir el \(n)"), systemImage: done ? "checkmark" : "plus")
                        .font(.footnote.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(done ? Color.quiet : Color.ink)
                        .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 10)
                        .background(Color.soft, in: Corners.pill).contentShape(Rectangle())
                }
                .buttonStyle(Springy()).disabled(done || asked.going.contains(r.title))
                .accessibilityLabel(done ? tr("Tomo \(n) pedido") : tr("Pedir el tomo \(n) de \(gap.name)"))
            }
        }
    }
}

/// At the foot of a series, the ones it lacks.
struct MissingVolumes: View {
    let name: String, books: [Book]
    @EnvironmentObject private var model: AppModel
    @StateObject private var asked = Asked()
    var body: some View {
        let gaps = Series.missing(in: books)
        if !gaps.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(gaps.count == 1 ? tr("Falta 1 tomo") : tr("Faltan \(gaps.count) tomos")).font(.callout.weight(.medium))
                Wanting(gap: SeriesGap(name: name, authors: Array((books.first?.authors ?? []).prefix(2)), have: [], missing: gaps, book: nil), asked: asked)
            }
            .card().task { await asked.load(model) }
        }
    }
}
