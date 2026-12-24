import LeerCore
import SwiftUI

/// What could be better in the library, each thing leading to its books.
struct HealthView: View {
    @EnvironmentObject private var model: AppModel
    @State private var now: Overview?
    @State private var problem = ""
    private struct Matter: Identifiable { let filter: BookFilter, icon: String, count: Int?; var id: BookFilter { filter } }

    private func matters(_ o: Overview) -> [Matter] {
        var all = [Matter(filter: .faults, icon: "exclamationmark.triangle", count: o.faults), Matter(filter: .repeated, icon: "square.on.square", count: o.repeated), Matter(filter: .missing, icon: "questionmark.folder", count: o.missing),
                   Matter(filter: .nocover, icon: "photo", count: o.noCover), Matter(filter: .noauthor, icon: "person.crop.circle.badge.questionmark", count: o.noAuthor)]
        // An earlier server does not know how to look for these.
        if let n = o.noCategory { all.append(Matter(filter: .nocategory, icon: "folder", count: n)) }
        if let n = o.noAbout { all.append(Matter(filter: .noabout, icon: "text.alignleft", count: n)) }
        if let n = o.noYear { all.append(Matter(filter: .noyear, icon: "calendar", count: n)) }
        return all
    }
    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { await load() } }
            if let o = now { lists(o); check(o.check) } else if problem.isEmpty { ProgressView().frame(maxWidth: .infinity) }
        }
        .settles(on: now)
        .navigationTitle(tr("Salud de la biblioteca")).navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .onAppear { Desk.shared.set(nil) }
        .task { while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(now?.check.running == true ? 2 : 60)) } }
    }
    @ViewBuilder private func lists(_ o: Overview) -> some View {
        let all = matters(o), some = all.filter { $0.count != 0 }, none = all.filter { $0.count == 0 }
        if !some.isEmpty { Section { ForEach(some) { row($0) } } header: { Text(tr("Se puede mejorar")) } footer: { Text(tr("Toca una lista para arreglar sus libros uno tras otro, o varios a la vez.")) } }
        if !none.isEmpty { Section(tr("En orden")) { Label(none.map(\.filter.name).joined(separator: "\n"), systemImage: "checkmark").font(.callout).foregroundStyle(Color.quiet) } }
        if let n = o.unread, n > 0 { Section { row(Matter(filter: .unread, icon: "book.closed", count: n)) } footer: { Text(tr("Libros que nadie ha abierto todavía.")) } }
    }
    private func row(_ m: Matter) -> some View {
        NavigationLink(value: Office.books(m.filter)) {
            HStack { Label(m.filter.name, systemImage: m.icon); Spacer(); if let n = m.count { Text(n.written).font(.callout).monospacedDigit().foregroundStyle(Color.quiet).contentTransition(.numericText()) } }
        }
    }
    private func check(_ c: Overview.Check) -> some View {
        Section {
            if c.running {
                VStack(alignment: .leading, spacing: 8) { Text(tr("Revisando \(c.done.written) de \(c.total.written)")).font(.callout).monospacedDigit(); Meter(value: c.total > 0 ? Double(c.done) / Double(c.total) : 0) }.padding(.vertical, 4)
            } else { Button { start() } label: { Label(tr("Revisar si hay libros dañados"), systemImage: "stethoscope") } }
        } footer: { Text(c.at.map { tr("Última revisión: \(Format.lately($0)).") } ?? tr("Abre todos los libros para ver si se pueden leer. Se puede seguir usando la biblioteca mientras tanto.")) }
    }
    private func start() { Task { do { try await model.api?.checkBooks(); Haptic.done() } catch { model.say(model.message(error)) }; await load() } }
    private func load() async { do { now = try await model.api?.overview(); problem = "" } catch { if !Task.isCancelled { problem = model.message(error) } } }
}

/// How much is read, among everyone. Never who.
struct ActivityView: View {
    @EnvironmentObject private var model: AppModel
    @State private var now: Overview?
    @State private var problem = ""
    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { await load() } }
            if let o = now { charts(o.lastDays(until: Day.today())); popular(o) } else if problem.isEmpty { ProgressView().frame(maxWidth: .infinity) }
        }
        .navigationTitle(tr("Actividad")).navigationBarTitleDisplayMode(.inline)
        .task { await load() }.refreshable { await load() }
    }
    @ViewBuilder private func charts(_ days: [Overview.Read]) -> some View {
        if days.isEmpty { Text(tr("Tu servidor es de una versión anterior: actualízalo para ver la actividad por días.")).foregroundStyle(Color.quiet) } else {
            Section { DayBars(title: tr("Tiempo de lectura"), bars: days.map { .init(day: $0.day, value: $0.seconds, text: $0.seconds > 0 ? Format.duration($0.seconds) : tr("Nada")) }, total: Format.duration(days.reduce(0) { $0 + $1.seconds })) }
            Section { DayBars(title: tr("Libros abiertos cada día"), bars: days.map { .init(day: $0.day, value: Double($0.books), text: $0.books == 1 ? tr("1 libro") : tr("\($0.books) libros")) }, total: tr("\(average(days)) al día, de media")) } footer: { Text(tr("Entre todos los lectores, sin decir quién lee qué.")) }
        }
    }
    private func average(_ d: [Overview.Read]) -> String { (Double(d.reduce(0) { $0 + $1.books }) / Double(max(1, d.count))).formatted(.number.precision(.fractionLength(0...1)).locale(Language.locale)) }
    @ViewBuilder private func popular(_ o: Overview) -> some View {
        if !o.popular.isEmpty { Section(tr("Lo más leído este mes")) { ForEach(o.popular, id: \.book.id) { p in NavigationLink(value: p.book) { BookLine(book: p.book, detail: p.readers == 1 ? tr("1 lector") : tr("\(p.readers) lectores")) } } } }
    }
    private func load() async { do { now = try await model.api?.overview(); problem = "" } catch { if !Task.isCancelled { problem = model.message(error) } } }
}

/// The list a book was opened from, for its page to go on to the next.
@MainActor final class Desk {
    static let shared = Desk()
    var round: Round?
    var more: ((Int) async throws -> ManagedPage)?
    func set(_ r: Round?, more: ((Int) async throws -> ManagedPage)? = nil) { round = r; self.more = more }
}

/// All the books, to look for what has to be changed and change it one by one or several at once.
struct ManagedBooksView: View {
    @State var filter: BookFilter
    @EnvironmentObject private var model: AppModel
    @State private var text = ""
    @State private var category: String?
    @State private var sort = ManagedSort.title
    @State private var categories: [String] = []
    @State private var items: [ManagedBook] = []
    @State private var total: Int?
    @State private var page = 0
    @State private var loading = false
    @State private var problem = ""
    /// The server knows the filters and the changes in several.
    @State private var modern = false
    /// The page that did not come, to ask for that one again.
    @State private var failed = 0
    @State private var choosing = false
    @State private var chosen: Set<String> = []
    @State private var changing = false
    @State private var gathering = false
    /// The last change in several, while it can be taken back.
    @State private var last: (undo: Int, count: Int)?
    /// What the list shows was asked with. Coming back to it does not ask again, nor take the person to the top.
    @State private var got = ""
    private var asked: String { [filter.rawValue, category ?? "", sort.rawValue, text].joined(separator: "|") }

    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { await load(failed) } }
            if last != nil { Section { undoRow } }
            Section {
                ForEach(items) { b in
                    line(b).onAppear { if b.id == items.last?.id, items.count < total ?? 0 { Task { await load(page + 1) } } }
                }
            } header: { if let total { count(total) } }
            if loading { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
        }
        .overlay { if total == 0, problem.isEmpty { Blank(icon: "checkmark.circle", title: tr("No hay ninguno")) } }
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Título, autor o serie")).autocorrectionDisabled()
        .navigationTitle(choosing ? (chosen.count == 1 ? tr("1 elegido") : tr("\(chosen.count) elegidos")) : filter.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { tools }
        .safeAreaInset(edge: .bottom) { if choosing { foot } }
        .settles(on: choosing)
        .task(id: asked + "|\(model.changes)") { await follow() }
        .task { categories = (try? await model.api?.categories().map(\.name)) ?? [] }
        .onAppear { share() }
        .refreshable { await load(0) }
        .sheet(isPresented: $changing) { SeveralSheet(ids: Array(chosen), categories: categories) { undo, n in last = (undo, n); choosing = false; chosen = []; model.reload() }.environmentObject(model).tint(Color.ink) }
    }

    private func count(_ n: Int) -> some View {
        HStack {
            Text(n == 1 ? tr("1 libro") : tr("\(n.written) libros")).font(.footnote).foregroundStyle(Color.quiet)
            Spacer()
            if let category {
                Button { self.category = nil } label: { HStack(spacing: 6) { Text(category).lineLimit(1); Image(systemName: "xmark").imageScale(.small) }.font(.footnote.weight(.medium)) }
                    .buttonStyle(.borderless).accessibilityLabel(tr("Quitar el filtro \(category)"))
            }
        }.textCase(nil)
    }
    @ViewBuilder private var undoRow: some View {
        if let last {
            HStack {
                Label(last.count == 1 ? tr("1 libro cambiado") : tr("\(last.count) libros cambiados"), systemImage: "checkmark").font(.callout)
                Spacer()
                Button(tr("Deshacer")) { takeBack(last.undo) }.font(.callout.weight(.semibold)).buttonStyle(.borderless)
            }.transition(.opacity)
        }
    }
    @ViewBuilder private func line(_ b: ManagedBook) -> some View {
        if choosing {
            let on = chosen.contains(b.id)
            Button { toggle(b.id) } label: {
                HStack(spacing: 14) { Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? Color.leaf : Color.quiet).morphs(); ManagedRow(book: b); Spacer(minLength: 0) }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
        } else { NavigationLink(value: Managing(id: b.id)) { ManagedRow(book: b) } }
    }
    private func toggle(_ id: String) {
        if chosen.contains(id) { chosen.remove(id) } else if chosen.count < API.mostAtOnce { chosen.insert(id) } else { model.say(tr("Como mucho, \(API.mostAtOnce) a la vez")) }
        Haptic.tap()
    }

    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            if choosing { Button(tr("Listo")) { choosing = false; chosen = [] } } else {
                Menu { menu } label: { Image(systemName: category == nil && filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }.accessibilityLabel(tr("Filtrar"))
            }
        }
    }
    @ViewBuilder private var menu: some View {
        if modern { Section { Button { choosing = true } label: { Label(tr("Elegir varios"), systemImage: "checkmark.circle") } } }
        Picker(tr("Mostrar"), selection: $filter) { ForEach(BookFilter.allCases.filter { modern || !$0.isNew }, id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.menu)
        if modern {
            Picker(tr("Categoría"), selection: $category) { Text(tr("Todas")).tag(String?.none); ForEach(categories, id: \.self) { Text($0).tag(Optional($0)) } }.pickerStyle(.menu)
            Picker(tr("Ordenar"), selection: $sort) { ForEach(ManagedSort.allCases, id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.menu)
        }
    }
    private var foot: some View {
        HStack(spacing: 14) {
            let all = min(total ?? 0, API.mostAtOnce)
            Button { chosen.isEmpty ? gather() : (chosen = []) } label: { DoingLabel(text: chosen.isEmpty ? tr("Elegir \(all.written)") : tr("Ninguno"), state: gathering ? .going : .nothing) }.font(.subheadline.weight(.medium)).frame(minHeight: 44).disabled(gathering || all == 0)
            Button { changing = true } label: { Text(tr("Cambiar")).frame(maxWidth: .infinity) }.buttonStyle(.main).disabled(chosen.isEmpty)
        }
        .padding(.horizontal, 20).padding(.vertical, 10).background(Color.page).transition(.move(edge: .bottom).combined(with: .opacity))
    }
    /// All those of the list, also the ones not shown yet.
    private func gather() {
        gathering = true
        let what = asked
        Task {
            defer { gathering = false }
            while items.count < min(total ?? 0, API.mostAtOnce), what == asked, choosing {
                if loading { try? await Task.sleep(for: .milliseconds(100)); continue }
                let before = items.count
                await load(page + 1)
                if items.count == before { break }
            }
            if what == asked, choosing { chosen = Set(items.prefix(API.mostAtOnce).map(\.id)) }
        }
    }
    private func takeBack(_ undo: Int) {
        Task { do { try await model.api?.undo(undo); last = nil; Haptic.done(); model.say(tr("Deshecho")); model.reload() } catch { if (error as? APIError)?.status == 404 { last = nil }; model.say(model.message(error)) } }
    }
    private func share() {
        guard let api = model.api, let total else { return }
        let f = filter, t = text, c = category, s = sort
        Desk.shared.set(Round(items.map(\.id), total: total)) { try await api.managed(f, text: t, category: c, sort: s, page: $0) }
    }
    private func follow() async {
        let now = asked + "|\(model.changes)"
        guard now != got else { return }
        if got.hasPrefix(asked + "|"), total != nil { await again() } else {
            if !text.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            await load(0)
        }
        if !Task.isCancelled, problem.isEmpty { got = now }
    }
    /// Something changed: the same stretch once more, put in its place in one go.
    private func again() async {
        guard let api = model.api else { return }
        let what = asked, upTo = min(page, 9)
        var new: [ManagedBook] = [], all = 0
        do {
            for n in 0...upTo {
                let p = try await api.managed(filter, text: text, category: category, sort: sort, page: n)
                new += p.items.filter { b in !new.contains { $0.id == b.id } }; all = p.total
                if p.items.isEmpty { break }
            }
        } catch { if !Task.isCancelled { failed = 0; problem = model.message(error) }; return }
        guard what == asked, !Task.isCancelled else { return }
        items = new; total = all; page = upTo; problem = ""
        share()
    }
    private func load(_ n: Int) async {
        if loading, n > 0 { return }
        let what = asked
        loading = true
        defer { loading = false }
        do {
            guard let p = try await model.api?.managed(filter, text: text, category: category, sort: sort, page: n), what == asked else { return }
            modern = p.filter != nil
            // It took it for all of them, and those are not the ones asked for.
            guard modern || !filter.isNew else { problem = tr("Tu servidor es de una versión anterior: actualízalo para usar todo el panel."); return }
            items = n == 0 ? p.items : items + p.items.filter { b in !items.contains { $0.id == b.id } }
            total = p.total; page = n; problem = ""
            share()
        } catch { if !Task.isCancelled, what == asked { failed = n; problem = model.message(error) } }
    }
}
extension ManagedSort {
    var name: String { switch self { case .title: return tr("Por título"); case .added: return tr("Los últimos primero"); case .readers: return tr("Los más leídos"); case .size: return tr("Los que más ocupan") } }
}

struct ManagedRow: View {
    let book: ManagedBook
    private var marks: String {
        [book.state == .hidden ? tr("oculto") : book.state == .missing ? tr("no está") : nil, book.sent ? tr("subido") : nil, book.newFile ? tr("archivo cambiado") : nil, book.edited ? tr("editado") : nil, book.fault,
         book.reports > 0 ? (book.reports == 1 ? tr("1 aviso") : tr("\(book.reports) avisos")) : nil].compactMap { $0 }.joined(separator: ", ")
    }
    var body: some View {
        HStack(spacing: 14) {
            Cover(book: book.book, width: 44).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(book.title).font(.callout.weight(.medium)).foregroundStyle(Color.ink).lineLimit(2)
                Text(book.authors.isEmpty ? tr("Sin autor") : book.authors.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1)
                if !marks.isEmpty { Text(marks).font(.caption.weight(.medium)).foregroundStyle(book.fault == nil && book.reports == 0 ? Color.leaf : Color.danger).lineLimit(2) }
            }
        }
    }
}

/// The same change for several books. What is left empty stays as it is in each.
private struct SeveralSheet: View {
    let ids: [String]
    let categories: [String]
    let done: (Int, Int) -> Void
    private enum Seen: Hashable { case same, visible, hidden }
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var category = ""
    @State private var series = ""
    @State private var authors = ""
    @State private var language = ""
    @State private var seen = Seen.same
    @State private var state = Doing.nothing
    @State private var problem = ""

    private func clean(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var edit: BookEdit {
        var e = BookEdit(hidden: seen == .same ? nil : seen == .hidden)
        if !clean(category).isEmpty { e.category = clean(category) }
        if !clean(series).isEmpty { e.series = clean(series) }
        if !clean(language).isEmpty { e.language = clean(language) }
        let people = BookEdit.people(authors)
        if !people.isEmpty { e.authors = people }
        return e
    }
    /// What is about to happen, a line for each thing.
    private var summary: [String] {
        let e = edit
        return [e.category.map { tr("Categoría: \($0)") }, e.series.map { tr("Serie: \($0)") }, e.authors.map { tr("Autores: \($0.joined(separator: ", "))") }, e.language.map { tr("Idioma: \($0)") }, e.hidden.map { $0 ? tr("Se retiran de la biblioteca") : tr("Se publican en la biblioteca") }].compactMap { $0 }
    }

    var body: some View {
        NavigationStack {
            PageForm {
                Section {
                    HStack {
                        TextField(tr("Categoría"), text: $category)
                        Menu { ForEach(categories, id: \.self) { c in Button(c) { category = c } } } label: { Image(systemName: "chevron.up.chevron.down").frame(width: 36, height: 36) }.accessibilityLabel(tr("Elegir una categoría"))
                    }
                    TextField(tr("Serie"), text: $series)
                    TextField(tr("Autores, uno en cada línea"), text: $authors, axis: .vertical).lineLimit(1...4)
                    TextField(tr("Idioma: es, en, ca"), text: $language).textInputAutocapitalization(.never)
                    Picker(tr("En la biblioteca"), selection: $seen) { Text(tr("Sin cambios")).tag(Seen.same); Text(tr("Publicados")).tag(Seen.visible); Text(tr("Retirados")).tag(Seen.hidden) }
                } footer: { Text(tr("Lo que dejes vacío se queda como está en cada libro.")) }
                if !summary.isEmpty {
                    Section { ForEach(summary, id: \.self) { Text($0) } } header: { Text(ids.count == 1 ? tr("Va a cambiar 1 libro") : tr("Van a cambiar \(ids.count) libros")) } footer: { Text(tr("Después podrás deshacerlo.")) }
                }
                if !problem.isEmpty { Wrong(text: problem) }
            }
            .settles(on: summary)
            .disabled(state != .nothing)
            .navigationTitle(ids.count == 1 ? tr("Cambiar 1 libro") : tr("Cambiar \(ids.count) libros")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button { apply() } label: { DoingLabel(text: tr("Aplicar"), state: state) }.disabled(edit.isEmpty) }
            }
            .interactiveDismissDisabled(state == .going || !edit.isEmpty)
        }
    }
    private func apply() {
        guard let api = model.api else { return }
        state = .going; problem = ""
        let e = edit
        Task {
            do {
                let undo = try await api.edit(several: ids, e)
                state = .done; Haptic.done(); done(undo, ids.count); dismiss()
            } catch { state = .nothing; problem = model.message(error) }
        }
    }
}
