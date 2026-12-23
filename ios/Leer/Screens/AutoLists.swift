import LeerCore
import SwiftUI

/// Lists nobody has to keep: each comes out of what has been read.
enum AutoList: String, CaseIterable { case nearly, sequels, forgotten
    var name: String {
        switch self {
        case .nearly: return tr("Casi terminados")
        case .sequels: return tr("Siguiente de tus series")
        case .forgotten: return tr("Los dejaste a medias")
        }
    }
    var icon: String { switch self { case .nearly: return "flag.checkered"; case .sequels: return "square.stack"; case .forgotten: return "clock.arrow.circlepath" } }
    /// What is in it, in a line.
    var text: String {
        switch self {
        case .nearly: return tr("Los que llevas al 75 % o más")
        case .sequels: return tr("Lo que toca en las que has leído")
        case .forgotten: return tr("Más de un mes sin abrirlos")
        }
    }
    var empty: (title: String, text: String) {
        switch self {
        case .nearly: return (tr("Nada a punto de acabar"), tr("Aquí saldrán los libros cuando te quede poco para terminarlos."))
        case .sequels: return (tr("Ninguna serie pendiente"), tr("Cuando termines un libro de una serie, aquí saldrá el siguiente."))
        case .forgotten: return (tr("No has dejado nada a medias"), tr("Aquí saldrán los que lleven más de un mes sin abrirse."))
        }
    }
}

/// The books of one of them.
struct AutoListView: View {
    let list: AutoList
    @EnvironmentObject private var model: AppModel
    @State private var books: [Book] = []
    @State private var ready = false
    @State private var problem = ""

    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { await load() }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            else if !ready { ForEach(0..<6, id: \.self) { _ in Ghost(height: 66).padding(.vertical, 4) } }
            ForEach(books) { b in line(b) }
        }
        .overlay { if ready, books.isEmpty, problem.isEmpty { Blank(icon: list.icon, title: list.empty.title, text: list.empty.text).allowsHitTesting(false) } }
        .navigationTitle(list.name)
        .refreshable { await load(again: true) }
        .whenBack(!problem.isEmpty) { await load() }
        .task(id: model.changes) { await load() }
    }

    @ViewBuilder private func line(_ b: Book) -> some View {
        let link = NavigationLink(value: b) { BookLine(book: b, detail: detail(b)) }
        if list == .sequels {
            link.bookMenu(b) { leaveOut(b) }.swipeActions { Button(tr("No me interesa")) { leaveOut(b) } }
        } else { link.bookMenu(b) }
    }
    private func detail(_ b: Book) -> String {
        switch list {
        case .nearly: return tr("Leído: \(Format.percent(b.progress ?? 0))")
        case .sequels: return b.series ?? ""
        case .forgotten: return b.readAt.map { Date(timeIntervalSince1970: $0 / 1000).formatted(.relative(presentation: .numeric).locale(Language.locale)) } ?? ""
        }
    }
    private func leaveOut(_ b: Book) { withAnimation { books.removeAll { $0.id == b.id } }; model.leaveOut(b) }

    private func load(again: Bool = false) async {
        do {
            let found: [Book]
            switch list {
            case .nearly: found = Nearly.find(in: try await model.begun())
            case .sequels: found = try await model.sequels(again: again)
            case .forgotten: found = Forgotten.find(in: try await model.begun())
            }
            guard !Task.isCancelled else { return }
            books = found; ready = true; problem = ""
        } catch { if !Task.isCancelled, books.isEmpty { problem = model.message(error) } }
    }
}

extension AppModel {
    private struct Kept: Codable { var key: String; var books: [Book] }

    /// Every book begun and not finished, with what this device has not sent yet. Without connection, those downloaded.
    func begun() async throws -> [Book] {
        guard let api, let store else { return [] }
        var q = Query(); q.status = .inProgress
        var all: [Book] = [], failure: Error?
        do { all = try await everything(q, upTo: 300) { try await api.books($0, page: $1) } } catch { failure = error }
        try Task.checkCancellation()
        let waiting = await store.unsentProgress(), there = Set(all.map(\.id))
        let here = downloads.items.map(\.book).filter { !there.contains($0.id) && (failure != nil || waiting[$0.id] != nil) }
        if let failure, here.isEmpty { throw failure }
        for var b in await withProgress(here) {
            if let at = await store.position(b.id)?.updatedAt { b.readAt = Double(at) }
            all.append(b)
        }
        return await Self.asItStands(all, store).filter { $0.finished != true && ($0.progress ?? 0) > 0 }
    }

    /// The next of each series read. Asked once a day, or when a book is finished here.
    func sequels(again: Bool = false) async throws -> [Book] {
        guard let api, let store else { return [] }
        let file = file("siguientes"), day = Day.today()
        let mine = await store.finished(year: String(day.prefix(4))).map(\.book)
        let key = "\(day)-\(mine.count)"
        let old = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }
        if let old, old.key == key, !again { return await stillNext(old.books, store) }
        do {
            var done = Query(), now = Query()
            done.status = .finished; now.status = .inProgress
            let ended = done, open = now
            async let finished = everything(ended, upTo: 2000) { try await api.books($0, page: $1) }
            async let reading = everything(open, upTo: 300) { try await api.books($0, page: $1) }
            var all = try await finished
            // Finished here a moment ago: the server may not know yet.
            let known = Set(all.map(\.id))
            for var b in mine where !known.contains(b.id) {
                guard let p = await store.position(b.id), p.finished else { continue }
                b.finished = true; b.readAt = Double(p.updatedAt); all.append(b)
            }
            let current = await Self.asItStands(try await reading, store).filter { $0.finished != true }
            let found = await Sequels.find(finished: all, reading: current) { name in await AppModel.asItStands(try await api.series(name), store) }
            try Task.checkCancellation()
            guard self.store === store else { return [] }
            if found.whole { try? JSONEncoder().encode(Kept(key: key, books: found.books)).write(to: file, options: .atomic) }
            return await stillNext(found.books, store)
        } catch {
            if let old, !Task.isCancelled { return await stillNext(old.books, store) }
            throw error
        }
    }
    /// Without those begun since, or that the person did not want.
    private func stillNext(_ books: [Book], _ store: Store) async -> [Book] {
        let no = await store.hiddenSuggestions().subtracting(wished.map(\.id))
        return await withProgress(books).filter { !no.contains($0.id) && $0.finished != true && ($0.progress ?? 0) == 0 }
    }
    /// A book as this device knows it, whether the server has answered or not.
    func standing(_ id: String, _ answer: Book?) async -> (progress: Double?, finished: Bool?)? {
        let here = await store?.position(id), newer = await store?.isDirty(id) ?? false
        if let here, newer || answer == nil { return (here.progress, here.finished) }
        return answer.map { ($0.progress, $0.finished) }
    }
    func leaveOut(_ b: Book) {
        Haptic.tap(); say(tr("No se volverá a sugerir"))
        Task { [store] in await store?.hideSuggestion(b.id) }
    }

    /// With what was read on this device and has not been sent, which is newer than what the server says.
    nonisolated static func asItStands(_ books: [Book], _ store: Store) async -> [Book] {
        var out = books
        for i in out.indices {
            guard await store.isDirty(out[i].id), let p = await store.position(out[i].id) else { continue }
            out[i].progress = p.progress; out[i].finished = p.finished; out[i].readAt = Double(p.updatedAt)
        }
        return out
    }
}
