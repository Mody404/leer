import LeerCore
import SwiftUI

struct LibraryView: View {
    @State var query: Query
    let title: String
    /// The whole library, with its ways in; otherwise the books of an author, a series or a genre.
    var isRoot = false
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: Downloads
    @EnvironmentObject private var look: Appearance
    @State private var typed = ""
    @State private var searchOpen = false
    @State private var stacks = Stacks()
    @State private var total: Int?
    @State private var page = 0
    @State private var pageSize = 60
    @State private var atEnd = false
    @State private var loading = false
    @State private var problem = ""
    @State private var offline = false
    @State private var moreFailed = false
    /// The letter the list starts at.
    @State private var letter: String?
    @State private var choosingLetter = false
    @State private var loaded: Asked?
    @State private var seen = 0
    /// Among the finished ones, those with stars, the most liked first.
    @State private var best = false
    @State private var stars: [String: Int] = [:]
    @State private var selecting = false
    @State private var chosen: [String: Book] = [:]
    @State private var confirming = false
    @Environment(\.dynamicTypeSize) private var letters

    private struct Asked: Equatable { var query: Query; var letter: String?; var best: Bool }
    private struct Reload: Equatable { var asked: Asked; var changes: Int }
    private var asked: Asked { Asked(query: query, letter: query.sort == .title ? letter : nil, best: best && query.status == .finished) }
    private var books: [Stacks.Stack] { stacks.list }
    /// Very large letters do not fit under a cover.
    private var listed: Bool { look.shelf == .list || letters.isAccessibilitySize }

    private var width: CGFloat { look.shelf == .big ? 156 : 104 }
    private var columns: [GridItem] {
        listed ? [GridItem(.adaptive(minimum: 300), spacing: 20, alignment: .leading)] : [GridItem(.adaptive(minimum: look.shelf == .big ? 146 : 98, maximum: width + 26), spacing: 14, alignment: .top)]
    }
    private static var statuses: [(Status, String)] { [(.all, tr("Todos")), (.inProgress, tr("En curso")), (.notStarted, tr("Sin empezar")), (.finished, tr("Terminados"))] }
    private static var sorts: [(Sort, String)] { [(.title, tr("Título")), (.author, tr("Autor")), (.added, tr("Añadidos hace poco"))] }
    private var recents: [String] { model.searches }

    var body: some View {
        searched
            .toolbar { if selecting { Button(tr("Listo")) { stopSelecting() } } else { menu } }
            .safeAreaInset(edge: .bottom) { if selecting { selectionBar } }
            .confirmationDialog(chosen.count == 1 ? tr("¿Marcar 1 libro como terminado?") : tr("¿Marcar \(chosen.count) libros como terminados?"), isPresented: $confirming, titleVisibility: .visible) {
                Button(tr("Marcar como terminados")) { let b = picked; stopSelecting(); Task { await model.markFinished(b) } }
            } message: { Text(tr("Pasarán a «Terminados».")) }
            .sheet(isPresented: $choosingLetter) { LetterSheet(chosen: letter) { l in choosingLetter = false; query.sort = .title; letter = l; Haptic.tap() } }
            .task(id: typed) {
                let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                if text == query.text { return }
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { letter = nil; query.text = text }
            }
            .task(id: Reload(asked: asked, changes: model.changes)) { await refresh() }
            .refreshable { await load() }
            .onAppear { takeSearch() }
            .onDisappear { if !query.text.isEmpty, !books.isEmpty { remember(query.text) } }
            .onChange(of: model.wantsSearch) { _ in takeSearch() }
    }

    private var heading: String {
        if !selecting { return title }
        return chosen.count == 1 ? tr("1 elegido") : tr("\(chosen.count) elegidos")
    }
    private var searched: some View {
        shelves
            .background(Color.page)
            .navigationTitle(heading)
            .modifier(SearchBox(text: $typed, open: $searchOpen))
            .searchSuggestions { suggestions }
            .onSubmit(of: .search) { remember(typed) }
            .autocorrectionDisabled()
            .whenBack(offline || !problem.isEmpty) { await load() }
    }

    private var shelves: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Picker(tr("Mostrar"), selection: $query.status) { ForEach(Self.statuses, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.segmented).id("arriba")
                    chips
                    if offline { offlineNote } else if !problem.isEmpty { Trouble(text: problem) { await load() } }
                    if let total, !loading || !books.isEmpty { Text(count(total)).font(.footnote).foregroundStyle(Color.quiet) }
                    if total == 0, !loading { nothing }
                    LazyVGrid(columns: columns, spacing: listed ? 14 : 22) {
                        if books.isEmpty && loading { ghosts }
                        ForEach(books) { s in place(s).onAppear { arrived(at: s.id) } }
                    }
                    .opacity(loading && !offline && loaded != asked && !books.isEmpty ? 0.45 : 1)
                    if moreFailed { Trouble(text: tr("No se han podido traer más libros.")) { moreFailed = false; await more() } }
                    else if loading && loaded == asked && !books.isEmpty { ProgressView().frame(maxWidth: .infinity).padding().accessibilityLabel(tr("Cargando")) }
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
            }
            .onChange(of: asked) { _ in reader.scrollTo("arriba", anchor: .top) }
        }
    }

    private func count(_ n: Int) -> String {
        n == 1 ? tr("1 libro") : tr("\(n.formatted(.number.locale(Language.locale))) libros")
    }

    private var menu: some View {
        Menu {
            Picker(tr("Ver como"), selection: $look.shelf) { ForEach(ShelfLayout.allCases, id: \.self) { Label($0.name, systemImage: $0.icon).tag($0) } }
            Picker(tr("Orden"), selection: $query.sort) { ForEach(Self.sorts, id: \.0) { Text($0.1).tag($0.0) } }
            Button { chosen = [:]; selecting = true } label: { Label(tr("Elegir varios"), systemImage: "checkmark.circle") }.disabled(books.isEmpty)
            if isRoot { Button { model.go(Room.lists, in: .library) } label: { Label(tr("Mis listas"), systemImage: "text.badge.plus") } }
        } label: { Image(systemName: "line.3.horizontal.decrease.circle") }
        .accessibilityLabel(tr("Ordenar y filtrar"))
    }

    // MARK: Above the books

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if let l = letter, query.sort == .title { Chip(text: l == Alphabet.others ? tr("Desde el final de la Z") : tr("Desde la \(l)"), removes: true) { letter = nil } }
                if query.sort != .title { Chip(text: query.sort == .author ? tr("Por autor") : tr("Por fecha"), removes: true) { query.sort = .title } }
                if query.status == .finished {
                    if best { Chip(text: tr("Mejor valorados"), removes: true) { best = false } } else { Chip(text: tr("Mejor valorados"), icon: "star") { best = true } }
                }
                if isRoot {
                    NavigationLink(value: Room.genres) { ChipLabel(text: tr("Géneros"), icon: "square.grid.2x2") }.buttonStyle(.plain)
                    NavigationLink(value: Room.writers) { ChipLabel(text: tr("Autores y series"), icon: "person.2") }.buttonStyle(.plain)
                    NavigationLink(value: Room.requests) { ChipLabel(text: tr("Pedir un libro"), icon: "text.badge.plus") }.buttonStyle(.plain)
                }
                if !offline, !asked.best, (total ?? 0) > pageSize || letter != nil { Chip(text: "A–Z", icon: "textformat.abc") { choosingLetter = true }.accessibilityLabel(tr("Ir a una letra")) }
            }
            .padding(.horizontal, 20)
        }
        .padding(.horizontal, -20)
    }

    private var offlineNote: some View {
        Trouble(text: tr("No se llega al servidor. Se muestra lo que tienes descargado.")) { await load() }
    }

    @ViewBuilder private var nothing: some View {
        if asked.best { Blank(icon: "star", title: tr("Aún no has puntuado ninguno"), text: tr("Las estrellas se ponen en la ficha de cada libro terminado.")) }
        else if !query.text.isEmpty { Blank(icon: "magnifyingglass", title: tr("Nada con «\(query.text)»"), text: offline ? tr("Solo se ha buscado en tus descargas.") : tr("Prueba con menos palabras, o con el nombre del autor.")) { if !offline { NavigationLink(value: Room.asking(query.text)) { Text(tr("Pedir este libro")) }.buttonStyle(Filled()) } } }
        else if query.status != .all { Blank(icon: "books.vertical", title: tr("No hay libros aquí")) { Button(tr("Ver todos")) { query.status = .all }.buttonStyle(Filled(secondary: true)) } }
        else { Blank(icon: "books.vertical", title: tr("No hay libros aquí")) }
    }

    @ViewBuilder private var suggestions: some View {
        if typed.isEmpty, !recents.isEmpty {
            Section(tr("Búsquedas recientes")) {
                ForEach(recents, id: \.self) { r in Label(r, systemImage: "clock").foregroundStyle(Color.ink).searchCompletion(r) }
                Button(tr("Borrar las búsquedas recientes")) { model.searches = [] }.font(.footnote).foregroundStyle(Color.quiet)
            }
        }
    }

    private func takeSearch() {
        guard isRoot, model.wantsSearch else { return }
        model.wantsSearch = false
        Task { try? await Task.sleep(for: .milliseconds(400)); searchOpen = true } // once the screen is in place
    }

    // MARK: Books

    private var ghosts: some View {
        ForEach(0..<12, id: \.self) { _ in Ghost(width: listed ? nil : width, height: listed ? 72 : width * 1.5) }
    }

    @ViewBuilder private func place(_ s: Stacks.Stack) -> some View {
        let b = s.book
        if selecting {
            Button { toggle(b) } label: { look(b, s.copies.count).overlay(alignment: .topTrailing) { mark(chosen[b.id] != nil) } }
                .buttonStyle(.plain).accessibilityAddTraits(chosen[b.id] != nil ? .isSelected : [])
        } else {
            NavigationLink(value: b) { look(b, s.copies.count) }.buttonStyle(.plain).bookMenu(b)
        }
    }
    @ViewBuilder private func look(_ b: Book, _ copies: Int) -> some View { if listed { line(b, copies) } else { cell(b, copies) } }
    private func mark(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? Color.onInk : Color.ink)
            .background(on ? Color.ink : Color.page.opacity(0.7), in: Circle()).padding(6)
    }

    // MARK: Several at once

    private var picked: [Book] { chosen.values.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
    private func toggle(_ b: Book) { if chosen[b.id] == nil { chosen[b.id] = b } else { chosen[b.id] = nil }; Haptic.tap() }
    private func stopSelecting() { selecting = false; chosen = [:] }
    private var selectionBar: some View {
        HStack {
            Button { model.keepSeries(picked, name: tr("Tu selección"), done: tr("Descargados")); stopSelecting() } label: { Label(tr("Descargar"), systemImage: "arrow.down.circle") }.disabled(downloads.batch != nil)
            Spacer()
            ListMenu(books: picked)
            Spacer()
            Button { confirming = true } label: { Label(tr("Terminados"), systemImage: "checkmark") }
        }
        .labelStyle(.titleAndIcon).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
        .frame(minHeight: 44).disabled(chosen.isEmpty).padding(.horizontal, 16).padding(.vertical, 6).background(.bar)
    }

    private func cell(_ b: Book, _ copies: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Cover(book: b, width: width)
            Text(b.title).font(.footnote.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
            ReadState(book: b)
            extras(b, copies)
        }
        .frame(width: width, alignment: .leading)
        .accessibilityElement(children: .ignore).accessibilityLabel(b.title).accessibilityValue(spoken(b)).accessibilityAddTraits(.isButton)
    }

    @ViewBuilder private func extras(_ b: Book, _ copies: Int) -> some View {
        if let n = stars[b.id], n > 0 { SmallStars(stars: n) }
        if copies > 1 { Text(tr("\(copies) copias")).font(.caption2).foregroundStyle(Color.quiet) }
    }

    private func line(_ b: Book, _ copies: Int) -> some View {
        HStack(spacing: 14) {
            Cover(book: b, width: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(b.title).font(.callout.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                Text([b.authors.joined(separator: ", "), b.series].compactMap { $0 }.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1)
                ReadState(book: b).frame(maxWidth: 160, alignment: .leading)
                extras(b, copies)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(b.title).accessibilityValue(spoken(b)).accessibilityAddTraits(.isButton)
    }
    private func spoken(_ b: Book) -> String {
        if b.finished == true { return tr("Leído") }
        if let p = b.progress, p > 0 { return Format.percent(p) }
        return ""
    }

    // MARK: Loading

    /// Coming back to the list keeps it as it was, however far down; only the books that changed are looked at again.
    private func refresh() async {
        let now = model.changes
        guard loaded == asked, !offline, problem.isEmpty else { await load(); return }
        guard now != seen else { return }
        guard let changed = model.changed(since: seen) else { await load(); return }
        for id in changed {
            guard stacks.ids.contains(id) else { continue }
            guard let fresh = try? await model.api?.book(id) else { if Task.isCancelled { return }; continue }
            stacks.update(id, progress: fresh.progress, finished: fresh.finished)
        }
        await readStars()
        seen = now
    }

    private func load() async {
        guard let api = model.api else { return }
        let want = asked, changes = model.changes
        loading = true; moreFailed = false
        // What was there stays, dimmed, until the answer comes: nothing blinks while typing.
        if loaded != want, offline { await showKept() }
        defer { if want == asked { loading = false } }
        // A server that takes its time should not keep anyone from what is on the device.
        let patience = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled, want == asked, loaded != want, !downloads.items.isEmpty { offline = true; await showKept() }
        }
        defer { patience.cancel() }
        do {
            if want.best {
                let all = try await everything(want.query, upTo: 2000) { q, page in try await api.books(q, page: page) }
                guard want == asked, !Task.isCancelled else { return }
                await showBest(all)
            } else if let l = want.letter {
                let spot = try await Alphabet.find(l) { p in try await api.books(want.query, page: p) }
                guard want == asked, !Task.isCancelled else { return }
                if let spot {
                    stacks = Stacks(spot.items); total = spot.total; page = spot.page; pageSize = spot.pageSize
                    atEnd = (spot.page + 1) * spot.pageSize >= spot.total
                } else { letter = nil; model.say(tr("No hay libros a partir de ahí")); return }
            } else {
                let first = try await api.books(want.query, page: 0)
                guard want == asked, !Task.isCancelled else { return }
                stacks = Stacks(first.items); total = first.total; page = 0
                if first.total > first.items.count { pageSize = max(1, first.items.count) }
                atEnd = first.items.count >= first.total
            }
            problem = ""; offline = false; loaded = want; seen = changes
            await readStars()
        } catch {
            guard want == asked, !Task.isCancelled, !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
            let down = error is URLError || (error as? APIError).map { $0.status >= 500 || !$0.fromServer } ?? false
            if down { offline = true; await showKept() } else {
                if loaded != want { stacks = Stacks(); total = nil; atEnd = true }
                problem = model.message(error)
            }
        }
    }

    private func showKept() async {
        let want = asked
        let mine = await model.withProgress(downloads.items.map(\.book))
        guard want == asked, offline else { return }
        let found = want.query.answer(from: mine)
        if want.best { await showBest(found) } else { stacks = Stacks(found); total = found.count; await readStars() }
        atEnd = true
    }
    private func showBest(_ all: [Book]) async {
        let given = await model.stars(of: all.map(\.id))
        let liked = all.filter { given[$0.id, default: 0] > 0 }
        // Those with the same stars stay in the order they came in.
        let sorted = liked.enumerated().sorted { a, b in
            let x = given[a.element.id, default: 0], y = given[b.element.id, default: 0]
            return x == y ? a.offset < b.offset : x > y
        }
        stars = given; stacks = Stacks(sorted.map(\.element), together: false); total = liked.count; atEnd = true
    }
    private func readStars() async {
        guard query.status == .finished else { return }
        stars = await model.stars(of: books.map(\.book.id))
    }
    private func remember(_ text: String) { let new = Recents.adding(text, to: recents); if new != recents { model.searches = new } }

    private func arrived(at id: String) {
        // A little before the end, so that the list never seems to stop.
        guard !atEnd, !loading, !moreFailed, books.suffix(18).contains(where: { $0.id == id }) else { return }
        Task { await more() }
    }
    private func more() async {
        guard let api = model.api, !loading, !atEnd, !offline, loaded == asked else { return }
        let want = asked
        loading = true
        defer { if want == asked { loading = false } }
        do {
            let next = try await api.books(want.query, page: page + 1)
            guard want == asked else { return }
            stacks.add(next.items)
            page += 1
            atEnd = next.items.isEmpty || (page + 1) * pageSize >= next.total
            await readStars()
        } catch { if want == asked { moreFailed = true } }
    }
}

/// The search box. Since iOS 17 it can be opened from elsewhere.
private struct SearchBox: ViewModifier {
    @Binding var text: String
    @Binding var open: Bool
    private var prompt: Text { Text(tr("Título, autor o serie")) }
    init(text: Binding<String>, open: Binding<Bool>) { _text = text; _open = open }
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.searchable(text: $text, isPresented: $open, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        } else {
            content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        }
    }
}

/// The alphabet, to go far down a long list at once.
private struct LetterSheet: View {
    let chosen: String?
    let choose: (String) -> Void
    private let columns = [GridItem(.adaptive(minimum: 52), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(Alphabet.letters, id: \.self) { l in
                        let on = l == chosen
                        Button { choose(l) } label: {
                            Text(l == Alphabet.others ? "Á ¿" : l).font(.title3.weight(.medium)).frame(maxWidth: .infinity, minHeight: 50)
                                .background(on ? Color.ink : Color.surface, in: RoundedRectangle(cornerRadius: min(12, Appearance.shared.corners.block)))
                                .foregroundStyle(on ? Color.onInk : Color.ink)
                        }
                        .buttonStyle(.plain).accessibilityLabel(l == Alphabet.others ? tr("Títulos que empiezan por acento o signo") : l)
                    }
                }
                .padding(20)
            }
            .background(Color.page)
            .navigationTitle(tr("Ir a una letra")).navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: Ways in

/// The genres of the library, with how many books each has.
struct GenresView: View {
    @EnvironmentObject private var model: AppModel
    @State private var all: [LeerCore.Category] = []
    @State private var ready = false
    @State private var problem = ""
    @State private var typed = ""
    @State private var byCount = false
    @State private var learned: [Genre: Int] = [:]

    private var shown: [LeerCore.Category] {
        let found = typed.isEmpty ? all : all.filter { $0.name.localizedStandardContains(typed) }
        return byCount ? found.sorted { ($1.count, $0.name) < ($0.count, $1.name) } : found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Folders by the kind of book they speak of, the kinds with most books first.
    private var kinds: [(genre: Genre, count: Int)] {
        var n: [Genre: Int] = learned
        for c in all { for g in Genre.of(c.name) { n[g, default: 0] += c.count } }
        return n.sorted { ($1.value, $0.key.name) < ($0.value, $1.key.name) }.map { ($0.key, $0.value) }
    }
    private var others: [LeerCore.Category] { typed.isEmpty ? shown.filter { Genre.of($0.name).isEmpty } : shown }

    var body: some View {
        List {
            if !problem.isEmpty { Trouble(text: problem) { await load() }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            if typed.isEmpty, !kinds.isEmpty {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                        ForEach(kinds, id: \.genre) { k in tile(k.genre, k.count) }
                    }
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
            }
            Section {
                if !ready && problem.isEmpty { ForEach(0..<10, id: \.self) { _ in Ghost(height: 20).padding(.vertical, 6) } }
                ForEach(others, id: \.name) { c in
                    NavigationLink(value: Shelf(title: c.name, category: c.name)) {
                        HStack { Text(c.name).foregroundStyle(Color.ink); Spacer(); Text(c.count.formatted(.number.locale(Language.locale))).monospacedDigit().foregroundStyle(Color.quiet) }
                    }
                    .accessibilityLabel(tr("\(c.name), \(c.count) libros"))
                }
            } header: { if typed.isEmpty, !kinds.isEmpty, !others.isEmpty { Text(tr("Otras carpetas")) } }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .overlay { if ready && shown.isEmpty { Blank(icon: "square.grid.2x2", title: typed.isEmpty ? tr("La biblioteca no tiene géneros") : tr("Nada con «\(typed)»")) } }
        .searchable(text: $typed, prompt: Text(tr("Buscar un género")))
        .navigationTitle(tr("Géneros"))
        .whenBack(!problem.isEmpty) { await load() }
        .toolbar {
            Menu { Picker(tr("Orden de las carpetas"), selection: $byCount) { Text(tr("Por nombre")).tag(false); Text(tr("Con más libros")).tag(true) } } label: { Image(systemName: "arrow.up.arrow.down") }.accessibilityLabel(tr("Ordenar"))
        }
        .task { if !ready { await load() } }
    }
    private func tile(_ g: Genre, _ n: Int) -> some View {
        // Each link by itself: in a list, a row with several would open them all.
        Button { model.go(GenreRoom(genre: g)) } label: {
            Painted(tone: Color(rgb: g.tone), scene: g.scene) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(g.name).font(.title(.title3)).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text(n == 1 ? tr("1 libro") : tr("\(n.formatted(.number.locale(Language.locale))) libros")).font(.footnote)
                }
                .padding(14).frame(maxWidth: .infinity, minHeight: 100, alignment: .leading)
            }
        }
        .buttonStyle(Pressed()).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
    private func load() async {
        learned = await Learned.shared.counts()
        do { all = try await model.api?.categories() ?? []; ready = true; problem = "" } catch { if !Task.isCancelled { problem = model.message(error) } }
    }
}

/// One kind of book: its folders, each with some of its books, and those that turned out to be of this kind.
struct GenreRoom: Hashable { let genre: Genre }
struct GenreView: View {
    let genre: Genre
    @EnvironmentObject private var model: AppModel
    @State private var rows: [(folder: LeerCore.Category, books: [Book])] = []
    @State private var learned: [Book] = []
    @State private var ready = false
    @State private var problem = ""
    @State private var unread = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                Toggle(tr("Solo sin empezar"), isOn: $unread).tint(Color.leaf)
                if !problem.isEmpty { Trouble(text: problem) { await load() } }
                else if !ready { ForEach(0..<3, id: \.self) { _ in GhostRow() } }
                ForEach(rows, id: \.folder.name) { r in
                    if !r.books.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            NavigationLink(value: Shelf(title: r.folder.name, category: r.folder.name)) {
                                HStack(spacing: 6) {
                                    Text(r.folder.name).font(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                                    Text(r.folder.count.formatted(.number.locale(Language.locale))).font(.subheadline).foregroundStyle(Color.quiet)
                                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet).accessibilityHidden(true)
                                }.frame(minHeight: 36)
                            }.buttonStyle(.plain)
                            row(r.books)
                        }
                    }
                }
                if !learned.isEmpty {
                    VStack(alignment: .leading, spacing: 14) { Text(rows.isEmpty ? tr("Los que conocemos") : tr("En otras carpetas")).font(.headline).foregroundStyle(Color.ink); row(learned) }
                }
                if ready, learned.isEmpty, rows.allSatisfy({ $0.books.isEmpty }) { Blank(icon: genre.icon, title: tr("Nada por aquí"), text: unread ? tr("Ya has empezado todos.") : "") }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(Color.page)
        .navigationTitle(genre.name)
        .whenBack(!problem.isEmpty) { await load() }
        .task(id: unread) { await load() }
    }
    private func row(_ books: [Book]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) { ForEach(books) { b in NavigationLink(value: b) { Cover(book: b, width: 104) }.buttonStyle(.plain).bookMenu(b) } }.padding(.bottom, 10)
        }
    }
    private func load() async {
        guard let api = model.api else { return }
        let onlyNew = unread
        do {
            let folders = try await api.categories().filter { Genre.of($0.name).contains(genre) }.sorted { ($1.count, $0.name) < ($0.count, $1.name) }
            var out: [(folder: LeerCore.Category, books: [Book])] = []
            for f in folders.prefix(12) {
                var q = Query(category: f.name); q.sort = .added
                if onlyNew { q.status = .notStarted }
                out.append((f, Array(try await api.books(q, page: 0).items.prefix(30))))
                guard !Task.isCancelled else { return }
                rows = out
            }
            rows = out
            learned = await model.withProgress(await Learned.shared.books(genre)).filter { !onlyNew || ($0.finished != true && ($0.progress ?? 0) == 0) }
            ready = true; problem = ""
        } catch { if !Task.isCancelled { problem = model.message(error) } }
    }
}

/// The authors of the library, each with their series. The server only lists books, so they are gathered from those as the list goes on.
struct WritersView: View {
    @EnvironmentObject private var model: AppModel
    @State private var writers: [Writer] = []
    @State private var typed = ""
    @State private var text = ""
    @State private var page = 0
    @State private var atEnd = false
    @State private var loading = false
    @State private var problem = ""
    @State private var loaded: String?

    var body: some View {
        List {
            ForEach(writers) { w in
                Section {
                    NavigationLink(value: Shelf(title: w.name, author: w.name)) { Text(w.name).font(.body.weight(.medium)).foregroundStyle(Color.ink) }
                    ForEach(w.series, id: \.self) { s in
                        NavigationLink(value: SeriesRoom(name: s)) { Label(s, systemImage: "square.stack").font(.subheadline).foregroundStyle(Color.quiet) }.accessibilityLabel(tr("Serie \(s)"))
                    }
                }
                .listRowBackground(Color.surface)
                .onAppear { if writers.suffix(12).contains(where: { $0.id == w.id }) { Task { await more() } } }
            }
            if !problem.isEmpty { Trouble(text: problem) { problem = ""; if loaded == text { await more() } else { await start() } }.listRowBackground(Color.clear).listRowInsets(EdgeInsets()) }
            else if loading { ForEach(0..<(writers.isEmpty ? 8 : 1), id: \.self) { _ in Ghost(height: 20).padding(.vertical, 6).listRowBackground(Color.surface) } }
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .overlay { if writers.isEmpty && !loading && problem.isEmpty && loaded != nil { Blank(icon: "person.2", title: text.isEmpty ? tr("No hay autores") : tr("Nada con «\(text)»")) } }
        .searchable(text: $typed, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(tr("Autor o serie"))).autocorrectionDisabled()
        .navigationTitle(tr("Autores y series"))
        .whenBack(!problem.isEmpty) { problem = ""; if loaded == text { await more() } else { await start() } }
        .task(id: typed) {
            let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
            if loaded == t, !writers.isEmpty || atEnd { return }
            if !t.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            if Task.isCancelled { return }
            text = t
            await start()
        }
    }

    private func start() async { writers = []; page = 0; atEnd = false; loading = false; loaded = text; await more() }

    private func more() async {
        guard let api = model.api, !loading, !atEnd, problem.isEmpty else { return }
        let want = text
        loading = true
        defer { if want == text { loading = false } }
        do {
            // Some pages bring nothing new: a single author may fill several.
            let before = writers.count
            while !atEnd, writers.count < before + 12 {
                var q = Query(); q.sort = .author; q.text = want
                let r = try await api.books(q, page: page)
                guard want == text, !Task.isCancelled else { return }
                writers = Writer.adding(r.items, to: writers)
                page += 1
                atEnd = r.items.isEmpty || page * 60 >= r.total
            }
        } catch { if want == text, !Task.isCancelled { problem = model.message(error) } }
    }
}

/// A series, whose books may carry its name with a number behind.
struct SeriesRoom: Hashable { let name: String }

struct SeriesView: View {
    let name: String
    @EnvironmentObject private var model: AppModel
    @State private var books: [Book] = []
    @State private var problem = ""
    @State private var ready = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !problem.isEmpty { Trouble(text: problem) { await load() } }
                if !books.isEmpty {
                    SeriesDownload(name: name, books: books)
                    ForEach(Array(books.enumerated()), id: \.element.id) { i, b in
                        NavigationLink(value: b) { SeriesLine(number: i + 1, book: b) }.buttonStyle(.plain).bookMenu(b)
                    }
                } else if ready { Blank(icon: "square.stack", title: tr("No hay libros de esta serie")) } else if problem.isEmpty { ForEach(0..<5, id: \.self) { _ in Ghost(height: 72) } }
            }
            .frame(maxWidth: 680).padding(20).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .navigationTitle(name)
        .whenBack(!problem.isEmpty) { await load() }
        .refreshable { await load() }
        .task(id: model.changes) { await load() }
    }
    private func load() async {
        do {
            let all = try await model.api?.series(name) ?? []
            guard !Task.isCancelled else { return }
            books = all; ready = true; problem = ""
        } catch { if !Task.isCancelled, books.isEmpty { problem = model.message(error) } }
    }
}

struct SeriesLine: View {
    let number: Int, book: Book
    @EnvironmentObject private var downloads: Downloads
    var body: some View {
        HStack(spacing: 14) {
            Text("\(number)").font(.footnote.weight(.medium)).monospacedDigit().foregroundStyle(Color.quiet).frame(minWidth: 22, alignment: .trailing)
            Cover(book: book, width: 48)
            VStack(alignment: .leading, spacing: 5) {
                Text(book.title).font(.callout.weight(.medium)).lineLimit(2).multilineTextAlignment(.leading)
                ReadState(book: book).frame(maxWidth: 180, alignment: .leading)
            }
            Spacer(minLength: 0)
            if downloads.has(book.id) { Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.quiet).accessibilityLabel(tr("Descargado")) }
        }
        .contentShape(Rectangle())
    }
}

/// Everything of a series that is not here yet, with how it is going.
struct SeriesDownload: View {
    let name: String, books: [Book]
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: Downloads

    var body: some View {
        let missing = books.filter { !downloads.has($0.id) }
        if let b = downloads.batch, Series.isSame(b.name, name) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(tr("Descargando \(min(b.done + 1, b.total)) de \(b.total)")).font(.subheadline.weight(.medium)).monospacedDigit()
                    Meter(value: (Double(b.done) + current) / Double(max(1, b.total)))
                }
                Button(tr("Cancelar")) { downloads.cancelBatch() }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .card()
        } else if missing.isEmpty {
            Label(tr("Serie descargada"), systemImage: "checkmark").font(.footnote).foregroundStyle(Color.quiet)
        } else {
            Button { model.keepSeries(books, name: name) } label: {
                Label(missing.count == books.count ? tr("Descargar la serie") : missing.count == 1 ? tr("Descargar el que falta") : tr("Descargar los \(missing.count) que faltan"), systemImage: "arrow.down").frame(maxWidth: .infinity)
            }
            .buttonStyle(Filled(secondary: true)).disabled(downloads.batch != nil)
        }
    }
    private var current: Double { books.compactMap { downloads.busy[$0.id] }.first ?? 0 }
}
