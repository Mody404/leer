import LeerCore
import SwiftUI

struct LibraryView: View {
    @State var query: Query
    let title: String
    /// The whole library, with its ways in; otherwise the books of an author, a series or a genre.
    var isRoot = false
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var look: Appearance
    @State private var typed = ""
    @State private var searchOpen = false
    @State private var stacks = Stacks()
    @State private var total: Int?
    /// The first page asked for, which is another one after going to a letter, and the last.
    @State private var firstPage = 0
    @State private var page = 0
    @State private var pageSize = 60
    /// The total as the server last told it: when it changes, the pages have moved.
    @State private var told = 0
    /// This server sorts "Élite" with the E, and can leave a format out.
    @State private var folded = false
    @State private var knowsFormats = false
    /// How many books are on the device. The downloads themselves are not listened to: the whole list would be drawn again with each one.
    @State private var keptCount = 0
    /// The width there is for the covers.
    @State private var room: CGFloat = UIScreen.main.bounds.width - 40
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
    /// Only what is on this device.
    @State private var here = false
    /// Authors and series with what was looked for in their name.
    @State private var names = Names()
    @State private var kin: [Kin] = []
    @State private var kinAsked = false
    @Environment(\.dynamicTypeSize) private var letters
    @Environment(\.accessibilityReduceMotion) private var still

    private static let sortKey = "orden-biblioteca"
    /// The whole library in the order it was last seen in on this device.
    static var kept: Query { var q = Query(); q.sort = UserDefaults.standard.string(forKey: sortKey).flatMap(Sort.init) ?? .title; return q }

    private struct Asked: Equatable { var query: Query; var letter: String?; var best: Bool; var here: Bool
        func fits(_ b: Book) -> Bool { query.format == nil || b.format == query.format }
    }
    private struct Reload: Equatable { var asked: Asked; var changes: Int; var kept: Int }
    private var asked: Asked { Asked(query: query, letter: query.sort == .title && !here ? letter : nil, best: best && query.status == .finished, here: here) }
    /// The first servers could not leave a format out: then it is done here with each page that comes, and what is shown is only of those looked at.
    private var sifting: Bool { query.format != nil && !knowsFormats && !here && !asked.best && !offline }
    private var filtered: Bool { query.format != nil || here }
    private func unfilter() { here = false; query.format = nil }
    private var books: [Stacks.Stack] { stacks.list }
    /// Very large letters do not fit under a cover.
    private var listed: Bool { look.shelf == .list || letters.isAccessibilitySize }

    /// As many covers as fit, and as wide as it takes to go from side to side.
    private var across: (count: Int, width: CGFloat) {
        let least: CGFloat = look.shelf == .big ? 146 : 98, gap = Self.gap, wide = max(room, least * 2 + gap)
        let n = max(2, Int((wide + gap) / (least + gap)))
        return (n, ((wide - gap * CGFloat(n - 1)) / CGFloat(n)).rounded(.down))
    }
    private static let gap: CGFloat = 16
    private var columns: [GridItem] {
        if listed { return [GridItem(.adaptive(minimum: 300), spacing: 20, alignment: .leading)] }
        let a = across
        return Array(repeating: GridItem(.fixed(a.width), spacing: Self.gap, alignment: .top), count: a.count)
    }
    private static var statuses: [(Status, String)] { [(.all, tr("Todos")), (.inProgress, tr("En curso")), (.notStarted, tr("Sin empezar")), (.finished, tr("Terminados"))] }
    private static var sorts: [(Sort, String)] { [(.title, tr("Título")), (.author, tr("Autor")), (.added, tr("Añadidos hace poco"))] }
    private var recents: [String] { model.searches }

    var body: some View {
        searched
            .toolbar { if selecting { Button(tr("Listo")) { stopSelecting() } } else { menu } }
            .safeAreaInset(edge: .bottom) { if selecting { SelectionBar(picked: picked, finish: { confirming = true }, done: stopSelecting) } }
            .confirmationDialog(chosen.count == 1 ? tr("¿Marcar 1 libro como terminado?") : tr("¿Marcar \(chosen.count) libros como terminados?"), isPresented: $confirming, titleVisibility: .visible) {
                Button(tr("Marcar como terminados")) { let b = picked; stopSelecting(); Task { await model.markFinished(b) } }
            } message: { Text(tr("Pasarán a «Terminados».")) }
            .sheet(isPresented: $choosingLetter) { LetterSheet(chosen: letter, folded: folded) { l in choosingLetter = false; query.sort = .title; letter = l; Haptic.tap() } }
            .task(id: typed) {
                let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
                if text == query.text { return }
                try? await Task.sleep(for: .milliseconds(300))
                if !Task.isCancelled { letter = nil; query.text = text }
            }
            .task(id: Reload(asked: asked, changes: model.changes, kept: here ? keptCount : 0)) { await refresh() }
            // In a task of its own: the one of the gesture is cancelled when the list is drawn again.
            .refreshable { await Task { await load() }.value }
            .onReceive(model.downloads.$items) { if keptCount != $0.count { keptCount = $0.count } }
            .onAppear { takeSearch() }
            .onDisappear { if !query.text.isEmpty, !books.isEmpty { remember(query.text) } }
            .onChange(of: model.wantsSearch) { _ in takeSearch() }
            .onChange(of: query.sort) { s in if isRoot { UserDefaults.standard.set(s.rawValue, forKey: Self.sortKey) } }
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
                    if isRoot { ways }
                    if hasChips { chips }
                    if offline { offlineNote } else if !problem.isEmpty { Trouble(text: problem) { await load() } }
                    if !names.isEmpty { namesRow }
                    if let total, !loading || !books.isEmpty { summary(total) }
                    if total != nil, books.isEmpty, atEnd, !loading { nothing }
                    LazyVGrid(columns: columns, alignment: .leading, spacing: listed ? 14 : 24) {
                        if books.isEmpty && loading { ghosts }
                        ForEach(books) { s in place(s).onAppear { arrived(at: s.id) } }
                    }
                    .opacity(loading && !offline && loaded != asked && !books.isEmpty ? 0.45 : 1)
                    if moreFailed { Trouble(text: tr("No se han podido traer más libros.")) { moreFailed = false; await more() } }
                    else if loading && loaded == asked && !books.isEmpty { ProgressView().frame(maxWidth: .infinity).padding().accessibilityLabel(tr("Cargando")) }
                    else if sifting, !atEnd, !loading, loaded == asked, let total { siftMore(total) }
                    if !kin.isEmpty, loaded == asked, atEnd { kinRow }
                    // Whatever fits on the screen, reaching the end asks for more.
                    if !atEnd, !sifting, !books.isEmpty, loaded == asked { Color.clear.frame(height: 1).id(page).onAppear { reached(page) }.accessibilityHidden(true) }
                }
                .padding(.horizontal, 20).padding(.bottom, 20)
            }
            .background { GeometryReader { g in Color.clear.onAppear { room = g.size.width - 40 }.onChange(of: g.size.width) { room = $0 - 40 } } }
            .task(id: atEnd && loaded == asked) { await findKin() }
            .onChange(of: asked) { _ in reader.scrollTo("arriba", anchor: .top) }
        }
    }

    private func count(_ n: Int) -> String {
        n == 1 ? tr("1 libro") : tr("\(n.formatted(.number.locale(Language.locale))) libros")
    }

    private func counted(_ n: Int) -> String {
        guard sifting else { return count(n) }
        let found = books.reduce(0) { $0 + $1.copies.count }
        return atEnd ? count(found) : tr("Encontrados por ahora: \(found)")
    }
    private func siftMore(_ total: Int) -> some View {
        VStack(spacing: 8) {
            Text(tr("Se han mirado \(min(total, (page + 1) * pageSize).formatted(.number.locale(Language.locale))) de \(total.formatted(.number.locale(Language.locale))) libros.")).font(.footnote).foregroundStyle(Color.quiet)
            Button(tr("Seguir buscando")) { Task { await more() } }.buttonStyle(Filled(secondary: true))
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 8)
    }

    private var namesRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(names.authors, id: \.self) { a in NavigationLink(value: Shelf(title: a, author: a)) { ChipLabel(text: a, icon: "person") }.accessibilityLabel(tr("Autor: \(a)")) }
                ForEach(names.series, id: \.self) { s in NavigationLink(value: SeriesRoom(name: s)) { ChipLabel(text: s, icon: "square.stack") }.accessibilityLabel(tr("Serie \(s)")) }
            }
            .buttonStyle(Pressed()).padding(.horizontal, 20)
        }
        .padding(.horizontal, -20)
    }

    // MARK: Authors alike

    private var kinRow: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(title: tr("Autores parecidos"))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(kin) { k in
                        NavigationLink(value: Shelf(title: k.name, author: k.name)) {
                            VStack(alignment: .leading, spacing: 6) {
                                Cover(book: k.book, width: 84)
                                Text(k.name).font(.footnote.weight(.medium)).foregroundStyle(Color.ink).lineLimit(2, reservesSpace: true)
                                Text(k.shared.joined(separator: ", ")).font(.caption2).foregroundStyle(Color.quiet).lineLimit(2, reservesSpace: true)
                            }
                            .multilineTextAlignment(.leading).frame(width: 96, alignment: .leading)
                        }
                        .buttonStyle(Pressed()).accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityLabel(k.name).accessibilityValue(k.shared.joined(separator: ", "))
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 14)
            }
            .padding(.horizontal, -20)
        }
        .padding(.top, 18)
    }
    /// Once, when all the books of an author are in sight and nothing is left out of them.
    private func findKin() async {
        guard let author = query.author, !kinAsked, atEnd, loaded == asked, !offline, !filtered, query.status == .all, query.text.isEmpty, let api = model.api else { return }
        let found = await Kin.find(author: author, books: books.map(\.book)) { try await api.books($0, page: $1) }
        guard !Task.isCancelled else { return }
        kinAsked = true; kin = found
    }

    private var menu: some View {
        Menu {
            Section {
                Button { chosen = [:]; selecting = true } label: { Label(tr("Elegir varios"), systemImage: "checkmark.circle") }.disabled(books.isEmpty)
                if isRoot { Button { model.go(Room.lists, in: .library) } label: { Label(tr("Mis listas"), systemImage: "text.badge.plus") } }
            }
            Section(tr("Orden")) { sortPicker }
            Section(tr("Formato")) {
                Picker(tr("Formato"), selection: $query.format) { Text(tr("Cualquier formato")).tag(BookFormat?.none); Text("EPUB").tag(BookFormat?.some(.epub)); Text("PDF").tag(BookFormat?.some(.pdf)) }
                Toggle(isOn: $here) { Label(tr("Solo lo descargado"), systemImage: "arrow.down.circle") }.toggleStyle(.automatic)
            }
            Section(tr("Ver como")) { Picker(tr("Ver como"), selection: $look.shelf) { ForEach(ShelfLayout.allCases, id: \.self) { Label($0.name, systemImage: $0.icon).tag($0) } } }
        } label: { Image(systemName: filtered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle").morphs() }
        .accessibilityLabel(tr("Ordenar y filtrar"))
    }
    private var sortPicker: some View { Picker(tr("Orden"), selection: $query.sort) { ForEach(Self.sorts, id: \.0) { Text($0.1).tag($0.0) } } }

    // MARK: Above the books

    private func strip(@ViewBuilder _ content: () -> some View) -> some View {
        ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { content() }.padding(.horizontal, 20) }.padding(.horizontal, -20)
    }
    /// Other ways into the library.
    private var ways: some View {
        strip {
            NavigationLink(value: Room.genres) { ChipLabel(text: tr("Géneros"), icon: "square.grid.2x2") }.buttonStyle(Pressed())
            NavigationLink(value: Room.writers) { ChipLabel(text: tr("Autores y series"), icon: "person.2") }.buttonStyle(Pressed())
            NavigationLink(value: Room.requests) { ChipLabel(text: tr("Pedir un libro"), icon: "text.badge.plus") }.buttonStyle(Pressed())
        }
    }
    private var hasChips: Bool { filtered || asked.letter != nil || query.status == .finished }
    /// What is being left out, each to be taken off with a touch.
    private var chips: some View {
        strip {
            if here { Chip(text: tr("Descargados"), removes: true) { here = false } }
            if let f = query.format { Chip(text: f.rawValue.uppercased(), removes: true) { query.format = nil } }
            if let l = asked.letter { Chip(text: l == Alphabet.others ? tr("Desde el final de la Z") : tr("Desde la \(l)"), removes: true) { letter = nil } }
            if query.status == .finished {
                if best { Chip(text: tr("Mejor valorados"), removes: true) { best = false } } else { Chip(text: tr("Mejor valorados"), icon: "star") { best = true } }
            }
        }
        .springs(on: asked)
    }
    private var canJump: Bool { !offline && !here && !asked.best && ((total ?? 0) > pageSize || letter != nil) }
    /// How many there are and in what order, right over them.
    private func summary(_ total: Int) -> some View {
        HStack(spacing: 4) {
            Text(counted(total)).font(.footnote).foregroundStyle(Color.quiet).frame(maxWidth: .infinity, alignment: .leading)
            if !asked.best, total > 1 { Menu { sortPicker } label: { small("arrow.up.arrow.down", sortName) }.accessibilityLabel(tr("Orden: \(sortName)")) }
            if canJump { Button { choosingLetter = true } label: { small("textformat.abc", "A–Z") }.buttonStyle(Pressed()).accessibilityLabel(tr("Ir a una letra")) }
        }
        .padding(.trailing, -8)
    }
    private var sortName: String { Self.sorts.first { $0.0 == query.sort }?.1 ?? "" }
    private func small(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 5) { Image(systemName: icon).imageScale(.small); Text(text).lineLimit(1) }
            .font(.footnote.weight(.semibold)).foregroundStyle(Color.ink).padding(.horizontal, 8).frame(minHeight: 44).contentShape(Rectangle())
    }

    private var offlineNote: some View {
        Trouble(text: tr("No se llega al servidor. Se muestra lo que tienes descargado.")) { await load() }
    }

    @ViewBuilder private var nothing: some View {
        if asked.best { Blank(icon: "star", title: tr("Aún no has puntuado ninguno"), text: tr("Las estrellas se ponen en la ficha de cada libro terminado.")) }
        else if !query.text.isEmpty { Blank(icon: "magnifyingglass", title: tr("Nada con «\(query.text)»"), text: offline || here ? tr("Solo se ha buscado en tus descargas.") : tr("Prueba con menos palabras, o con el nombre del autor.")) { if filtered { Button(tr("Quitar los filtros")) { unfilter() }.buttonStyle(Filled(secondary: true)) } else if !offline { NavigationLink(value: Room.asking(query.text)) { Text(tr("Pedir este libro")) }.buttonStyle(Filled()) } } }
        else if filtered { Blank(icon: "line.3.horizontal.decrease", title: tr("Nada con esos filtros")) { Button(tr("Quitar los filtros")) { unfilter() }.buttonStyle(Filled(secondary: true)) } }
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
        ForEach(0..<12, id: \.self) { _ in Ghost(width: listed ? nil : across.width, height: listed ? 72 : across.width * 1.5) }
    }

    @ViewBuilder private func place(_ s: Stacks.Stack) -> some View {
        let b = s.book
        if selecting {
            Button { toggle(b) } label: { look(b, s.copies.count).overlay(alignment: .topTrailing) { mark(chosen[b.id] != nil) } }
                .buttonStyle(.plain).accessibilityAddTraits(chosen[b.id] != nil ? .isSelected : [])
        } else {
            NavigationLink(value: b) { look(b, s.copies.count) }.buttonStyle(Pressed()).bookMenu(b)
        }
    }
    private func look(_ b: Book, _ copies: Int) -> some View {
        BookCell(book: b, copies: copies, stars: stars[b.id] ?? 0, width: listed ? nil : across.width, author: look.shelf == .big || query.sort == .author).equatable()
    }
    private func mark(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? Color.onMain : Color.ink).morphs()
            .background(on ? Color.main : Color.page.opacity(0.7), in: Circle()).springs(on: on, Motion.touch).padding(6)
    }

    // MARK: Several at once

    private var picked: [Book] { chosen.values.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
    private func toggle(_ b: Book) { if chosen[b.id] == nil { chosen[b.id] = b } else { chosen[b.id] = nil }; Haptic.tap() }
    private func stopSelecting() { selecting = false; chosen = [:] }
    // MARK: Loading

    /// Coming back to the list keeps it as it was, however far down; only the books that changed are looked at again.
    private func refresh() async {
        let now = model.changes
        guard loaded == asked, !here, !offline, problem.isEmpty else { await load(); return }
        // Back to what was on screen before the other answer came: nobody else would say that nothing is on its way.
        loading = false
        guard now != seen else { return }
        guard let changed = model.changed(since: seen), changed.count <= 12 else { await reread(); return }
        let want = asked
        var gone: Set<String> = [], missing = false
        for id in changed {
            let present = stacks.contains(id)
            // In a list of only some, one just begun or finished may have to come in.
            guard present || want.query.status != .all else { continue }
            let answer = try? await model.api?.book(id)
            if Task.isCancelled || want != asked { return }
            // What was just read may not have reached the server, or there may be no way to it.
            guard let fresh = await model.standing(id, answer) else { continue }
            let belongs = want.query.fits(progress: fresh.progress, finished: fresh.finished)
            if !present {
                if belongs, var b = answer { b.progress = fresh.progress; b.finished = fresh.finished; missing = missing || !want.query.answer(from: [b]).isEmpty }
            } else if belongs { stacks.update(id, progress: fresh.progress, finished: fresh.finished) } else { gone.insert(id) }
        }
        if missing { await reread(); return }
        if !gone.isEmpty { withAnimation(still ? nil : Motion.place) { stacks.remove(gone); if let t = total { total = max(0, t - gone.count) } } }
        await readStars()
        seen = now
    }

    /// The same pages again, all at once and in their place: whoever was far down stays there.
    private func reread() async {
        guard let api = model.api else { return }
        let want = asked, changes = model.changes, first = firstPage, last = page
        // A very long way down it is not worth it: what is there stays, and each book tells how it is when it is opened.
        guard last - first < 20 || want.query.status != .all else { seen = changes; return }
        guard !want.best else { await load(); return }
        var got: [Int: BookPage] = [:]
        for start in stride(from: first, through: last, by: 5) {
            await withTaskGroup(of: (Int, BookPage?).self) { group in
                for p in start...min(last, start + 4) { group.addTask { (p, try? await api.books(want.query, page: p)) } }
                for await (p, r) in group { got[p] = r }
            }
            // Without an answer it all stays as it is, to be asked another time. If more came meanwhile, too.
            guard want == asked, loaded == want, page == last, !Task.isCancelled, got.count == min(last, start + 4) - first + 1 else { return }
        }
        var all: [Book] = []
        for p in first...last { if let r = got[p] { all += p == first && want.letter != nil ? Alphabet.from(want.letter ?? "", in: r) : r.items } }
        all = await model.asItStands(all.filter(want.fits))
        guard want == asked, loaded == want, page == last else { return }
        stacks = Stacks(all)
        if let r = got[last] { hear(r); total = r.total; atEnd = r.items.isEmpty || (last + 1) * pageSize >= r.total }
        seen = changes
        await readStars()
    }
    private func hear(_ r: BookPage) { told = r.total; folded = r.sortsAsPeopleDo; knowsFormats = r.knowsFormats }

    private func load() async {
        guard let api = model.api else { return }
        let want = asked, changes = model.changes
        moreFailed = false
        if want.here { loading = false; await showHere(want, changes); return }
        loading = true
        // What was there stays, dimmed, until the answer comes: nothing blinks while typing.
        if loaded != want, offline { await showKept() }
        defer { if want == asked { loading = false } }
        // A server that takes its time should not keep anyone from what is on the device.
        let patience = Task {
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled, want == asked, loaded != want, !model.downloads.items.isEmpty { offline = true; await showKept() }
        }
        defer { patience.cancel() }
        do {
            if want.best {
                let all = try await everything(want.query, upTo: 2000) { q, page in try await api.books(q, page: page) }
                guard want == asked, !Task.isCancelled else { return }
                await showBest(all.filter(want.fits))
            } else if let l = want.letter {
                let spot = try await Alphabet.find(l) { p in try await api.books(want.query, page: p) }
                guard want == asked, !Task.isCancelled else { return }
                guard let spot else { loading = false; letter = nil; model.say(tr("No hay libros a partir de ahí")); return }
                var found = await model.asItStands(spot.items.filter(want.fits)), last = spot.page, end = (spot.page + 1) * spot.pageSize >= spot.total
                // Of a format there may be none on that very page.
                if found.count < 18, !end { let got = try await pages(from: spot.page + 1, want, api, size: spot.pageSize); found += got.items; last = got.last; end = got.end; hear(got.page) }
                guard want == asked, !Task.isCancelled else { return }
                stacks = Stacks(found); total = spot.total; told = spot.total; firstPage = spot.page; page = last; pageSize = spot.pageSize; atEnd = end
            } else {
                let got = try await pages(from: 0, want, api, size: pageSize)
                guard want == asked, !Task.isCancelled else { return }
                stacks = Stacks(got.items); total = got.page.total; firstPage = 0; page = got.last; atEnd = got.end
                if got.page.total > got.size { pageSize = got.size }
                hear(got.page)
            }
            names = isRoot && !want.query.text.isEmpty ? Names.matching(want.query.text, in: books.flatMap(\.copies)) : Names()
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

    /// One page or, when some books are left out here, a few more until there is something to look at.
    private func pages(from start: Int, _ want: Asked, _ api: API, size known: Int) async throws -> (items: [Book], page: BookPage, last: Int, size: Int, end: Bool) {
        var out: [Book] = [], p = start, size = known
        while true {
            let r = try await api.books(want.query, page: p)
            if p == 0 { size = max(1, r.items.count) }
            out += r.items.filter(want.fits)
            let end = r.items.isEmpty || (p + 1) * size >= r.total
            if want.query.format == nil || r.knowsFormats || end || out.count >= 18 || p - start >= 7 { return (await model.asItStands(out), r, p, size, end) }
            p += 1
        }
    }

    /// Everything downloaded is known here: there is no need to ask.
    private func showHere(_ want: Asked, _ changes: Int) async {
        let mine = await model.withProgress(model.downloads.items.map(\.book))
        guard want == asked, !Task.isCancelled else { return }
        let found = want.query.answer(from: mine).filter(want.fits)
        if want.best { await showBest(found) } else { stacks = Stacks(found); total = found.count; await readStars() }
        names = Names(); atEnd = true; problem = ""; offline = false; loaded = want; seen = changes
    }
    private func showKept() async {
        let want = asked
        let mine = await model.withProgress(model.downloads.items.map(\.book))
        guard want == asked, offline else { return }
        let found = want.query.answer(from: mine).filter(want.fits)
        if want.best { await showBest(found) } else { stacks = Stacks(found); total = found.count; await readStars() }
        names = Names(); atEnd = true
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
        guard !atEnd, !loading, !moreFailed, books.suffix(24).contains(where: { $0.id == id }) else { return }
        Task { await more() }
    }
    /// The end is in sight, perhaps before the last page has finished settling.
    private func reached(_ p: Int) {
        Task {
            while loading, page == p, loaded == asked { try? await Task.sleep(for: .milliseconds(100)) }
            if page == p, !moreFailed { await more() }
        }
    }
    private func more() async {
        guard let api = model.api, !loading, !atEnd, !offline, loaded == asked else { return }
        let want = asked, start = page + 1
        loading = true
        defer { if want == asked { loading = false } }
        do {
            var from = start
            while true {
                let next = try await pages(from: from, want, api, size: pageSize)
                // One read or added since moves the rest, and what was first on this page is now last on the one before.
                let before = next.page.total != told && start > 0 ? await model.asItStands(try await api.books(want.query, page: start - 1).items.filter(want.fits)) : []
                // The list may have been brought anew meanwhile, and this page is not the one that follows.
                guard want == asked, loaded == want, page + 1 == from else { return }
                let had = books.count
                // Going to a letter leaves out what comes before it.
                stacks.add((want.letter != nil && start - 1 == firstPage ? [] : before) + next.items)
                page = next.last; atEnd = next.end; hear(next.page); total = next.page.total
                // Copies of what is there take no place of their own, and nothing new would come into sight to ask for more.
                if atEnd || sifting || books.count > had { break }
                from = page + 1
            }
            await readStars()
        } catch { if want == asked { moreFailed = true } }
    }
}

/// A book in the library, under its cover or, without a width, beside it. It is only drawn again when something of it changes.
private struct BookCell: View, Equatable {
    let book: Book, copies: Int, stars: Int
    let width: CGFloat?
    let author: Bool
    nonisolated static func == (a: BookCell, b: BookCell) -> Bool { a.book == b.book && a.copies == b.copies && a.stars == b.stars && a.width == b.width && a.author == b.author }

    var body: some View {
        Group { if let width { cell(width) } else { line } }
            .accessibilityElement(children: .ignore).accessibilityLabel(book.title).accessibilityValue(spoken).accessibilityAddTraits(.isButton)
    }
    private func cell(_ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Cover(book: book, width: width).padding(.bottom, 5)
            Text(book.title).font(.footnote.weight(.medium)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
            if author, let a = book.authors.first { Text(a).font(.caption).foregroundStyle(Color.quiet).lineLimit(1) }
            state
        }
        .frame(width: width, alignment: .leading)
    }
    private var line: some View {
        HStack(spacing: 14) {
            Cover(book: book, width: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title).font(.callout.weight(.medium)).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                Text([book.authors.joined(separator: ", "), book.series ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1)
                state.frame(maxWidth: 160, alignment: .leading)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
    @ViewBuilder private var state: some View {
        ReadState(book: book)
        if stars > 0 { SmallStars(stars: stars) }
        if copies > 1 { Text(tr("\(copies) copias")).font(.caption2).foregroundStyle(Color.quiet) }
    }
    private var spoken: String {
        var out = [book.authors.first ?? ""]
        if book.finished == true { out.append(tr("Leído")) } else if let p = book.progress, p > 0 { out.append(Format.percent(p)) }
        if stars > 0 { out.append(stars == 1 ? tr("1 estrella") : tr("\(stars) estrellas")) }
        if copies > 1 { out.append(tr("\(copies) copias")) }
        return out.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// What can be done with several books at once.
private struct SelectionBar: View {
    let picked: [Book]
    let finish: () -> Void, done: () -> Void
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: Downloads
    var body: some View {
        HStack {
            Button { model.keepSeries(picked, name: tr("Tu selección"), done: tr("Descargados")); done() } label: { Label(tr("Descargar"), systemImage: "arrow.down.circle") }.disabled(downloads.batch != nil)
            Spacer()
            ListMenu(books: picked)
            Spacer()
            Button(action: finish) { Label(tr("Terminados"), systemImage: "checkmark") }
        }
        .labelStyle(.titleAndIcon).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
        .frame(minHeight: 44).disabled(picked.isEmpty).padding(.horizontal, 16).padding(.vertical, 6).background(.bar)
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
    /// With accents and signs in their place, there is nothing after the Z.
    let folded: Bool
    let choose: (String) -> Void
    private let columns = [GridItem(.adaptive(minimum: 52), spacing: 10)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(folded ? Alphabet.letters.filter { $0 != Alphabet.others } : Alphabet.letters, id: \.self) { l in
                        let on = l == chosen
                        Button { choose(l) } label: {
                            Text(l == Alphabet.others ? "Á ¿" : l).font(.title3.weight(.medium)).frame(maxWidth: .infinity, minHeight: 50)
                                .background(on ? Color.main : Color.surface, in: RoundedRectangle(cornerRadius: min(12, Appearance.shared.corners.block)))
                                .foregroundStyle(on ? Color.onMain : Color.ink)
                        }
                        .buttonStyle(Pressed()).accessibilityAddTraits(on ? .isSelected : []).accessibilityLabel(l == Alphabet.others ? tr("Títulos que empiezan por acento o signo") : l)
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
    /// Folders by the kind of book they speak of, the kinds with most books first; and those that speak of none. Worked out once.
    @State private var kinds: [(genre: Genre, count: Int)] = []
    @State private var plain: Set<String> = []

    private var shown: [LeerCore.Category] {
        let found = typed.isEmpty ? all : all.filter { $0.name.localizedStandardContains(typed) }
        return byCount ? found.sorted { ($1.count, $0.name) < ($0.count, $1.name) } : found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var others: [LeerCore.Category] { typed.isEmpty ? shown.filter { plain.contains($0.name) } : shown }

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
        do {
            let found = try await model.api?.categories() ?? []
            var n = await Learned.shared.counts(), none: Set<String> = []
            for c in found { let k = Genre.of(c.name); if k.isEmpty { none.insert(c.name) }; for g in k { n[g, default: 0] += c.count } }
            kinds = n.sorted { ($1.value, $0.key.name) < ($0.value, $1.key.name) }.map { ($0.key, $0.value) }
            plain = none; all = found; ready = true; problem = ""
        } catch { if !Task.isCancelled { problem = model.message(error) } }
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
    /// What was asked for last, and how many changes ago.
    @State private var seen: (unread: Bool, changes: Int)?
    private var asked: String { "\(unread)-\(model.changes)" }
    /// Another book having been read is no reason to bring them all again.
    private var stale: Bool {
        guard let seen, seen.unread == unread else { return true }
        guard let changed = model.changed(since: seen.changes) else { return true }
        return !changed.isDisjoint(with: Set((rows.flatMap(\.books) + learned).map(\.id)))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                Toggle(tr("Solo sin empezar"), isOn: $unread).toggleStyle(.soft)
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
                    VStack(alignment: .leading, spacing: 14) { Heading(title: rows.isEmpty ? tr("Los que conocemos") : tr("En otras carpetas")); row(learned) }
                }
                if ready, learned.isEmpty, rows.allSatisfy({ $0.books.isEmpty }) { Blank(icon: genre.icon, title: tr("Nada por aquí"), text: unread ? tr("Ya has empezado todos.") : "") }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(Color.page)
        .navigationTitle(genre.name)
        .whenBack(!problem.isEmpty) { await load() }
        .refreshable { await load() }
        .task(id: asked) { if stale { await load() } else { seen?.changes = model.changes } }
    }
    private func row(_ books: [Book]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) { ForEach(books) { b in NavigationLink(value: b) { Cover(book: b, width: 104) }.buttonStyle(Pressed()).bookMenu(b) } }.padding(.horizontal, 20).padding(.bottom, 14)
        }
        .padding(.horizontal, -20)
    }
    private func load() async {
        guard let api = model.api else { return }
        let onlyNew = unread, now = model.changes
        do {
            let folders = Array(try await api.categories().filter { Genre.of($0.name).contains(genre) }.sorted { ($1.count, $0.name) < ($0.count, $1.name) }.prefix(12))
            var got: [Int: [Book]] = [:]
            try await withThrowingTaskGroup(of: (Int, [Book]).self) { group in
                for (i, f) in folders.enumerated() {
                    group.addTask {
                        var q = Query(category: f.name); q.sort = .added
                        if onlyNew { q.status = .notStarted }
                        return (i, Array(try await api.books(q, page: 0).items.prefix(30)))
                    }
                }
                for try await (i, books) in group {
                    got[i] = await model.asItStands(books)
                    // The first time as they arrive, each in its place; later all at once, or the page would jump to its top.
                    if !ready, !Task.isCancelled { rows = folders.enumerated().compactMap { n, f in got[n].map { (f, $0) } } }
                }
            }
            guard !Task.isCancelled, onlyNew == unread else { return }
            rows = folders.enumerated().compactMap { n, f in got[n].map { (f, $0) } }
            learned = await model.withProgress(await Learned.shared.books(genre)).filter { !onlyNew || ($0.finished != true && ($0.progress ?? 0) == 0) }
            ready = true; problem = ""; seen = (onlyNew, now)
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
    @State private var anew = false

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

    /// What was there stays until the first answer: nothing blinks while typing.
    private func start() async { anew = true; page = 0; atEnd = false; loading = false; loaded = text; await more() }

    private func more() async {
        guard let api = model.api, !loading, !atEnd, problem.isEmpty else { return }
        let want = text
        loading = true
        defer { if want == text { loading = false } }
        do {
            // Some pages bring nothing new: a single author may fill several.
            let before = anew ? 0 : writers.count
            while !atEnd, anew || writers.count < before + 12 {
                var q = Query(); q.sort = .author; q.text = want
                let r = try await api.books(q, page: page)
                guard want == text, !Task.isCancelled else { return }
                writers = Writer.adding(r.items, to: anew ? [] : writers); anew = false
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
            LazyVStack(alignment: .leading, spacing: 18) {
                if !problem.isEmpty { Trouble(text: problem) { await load() } }
                if !books.isEmpty {
                    if let next = Sequels.current(in: books) {
                        let begun = (next.progress ?? 0) > 0 || books.contains { $0.finished == true }
                        Button { model.read(next) } label: { Label(begun ? tr("Seguir con «\(next.title)»") : tr("Empezar por «\(next.title)»"), systemImage: "book.fill").lineLimit(2).frame(maxWidth: .infinity) }.buttonStyle(Filled())
                    }
                    SeriesDownload(name: name, books: books)
                    Text(tr("\(books.filter { $0.finished == true }.count) de \(books.count) leídos")).font(.footnote).foregroundStyle(Color.quiet)
                    ForEach(Array(books.enumerated()), id: \.element.id) { i, b in
                        NavigationLink(value: b) { SeriesLine(number: b.volume.flatMap { Int(exactly: $0) } ?? i + 1, book: b) }.buttonStyle(.plain).bookMenu(b)
                    }
                    MissingVolumes(name: name, books: books)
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
                    Arrival(anyOf: books.map(\.id)) { f in Meter(value: (Double(b.done) + (f ?? 0)) / Double(max(1, b.total))) }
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
}
