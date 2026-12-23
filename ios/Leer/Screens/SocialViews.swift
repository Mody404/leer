import LeerCore
import SwiftUI

/// Asking the library for a book or a series, with the names completed as they are written.
struct RequestsView: View {
    @EnvironmentObject private var model: AppModel
    @State var typed = ""
    @State private var found: [Wanted] = []
    @State private var library: [Book] = []
    @State private var mine: [BookRequest] = []
    @State private var looking = false
    @State private var searched = ""
    @State private var problem = ""
    @State private var unsupported = false
    @FocusState private var writing: Bool

    private var text: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        PageList {
            if unsupported { Blank(icon: "tray", title: tr("Tu servidor aún no admite peticiones"), text: tr("Hay que actualizarlo.")).listRowBackground(Color.clear) } else {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet).accessibilityHidden(true)
                        TextField(tr("Título, autor o serie"), text: $typed).focused($writing).autocorrectionDisabled().submitLabel(.search)
                        if looking { ProgressView() } else if !typed.isEmpty { Button { typed = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.quiet).frame(width: 44, height: 44) }.buttonStyle(.plain).accessibilityLabel(tr("Borrar lo escrito")) }
                    }.frame(minHeight: 40)
                }
                if !text.isEmpty {
                    Section {
                        ForEach(found.prefix(12)) { w in row(w) }
                        if searched == text, !looking { asIs }
                    } footer: { Text(tr("Los nombres vienen de Apple Books, que solo recibe lo que escribes.")) }
                }
                if !problem.isEmpty { Trouble(text: problem) { await load() } }
                if text.isEmpty {
                    Section { NavigationLink(value: Room.gaps) { Label(tr("Series incompletas"), systemImage: "square.stack.3d.down.right").frame(minHeight: 36) } }
                    if mine.isEmpty { Blank(icon: "text.badge.plus", title: tr("Pide lo que eches en falta"), text: tr("Escribe un libro o una serie. Quien lleva la biblioteca verá tu petición, y te avisaremos cuando llegue.")).listRowBackground(Color.clear) }
                    else { Section(tr("Tus peticiones")) { ForEach(mine) { r in RequestRow(request: r).swipeActions { Button(tr("Quitar"), role: .destructive) { withdraw(r) } } } } }
                }
            }
        }
        .settles(on: found).settles(on: mine)
        .navigationTitle(tr("Pedir un libro"))
        .task { await load(); if mine.isEmpty { writing = true } }
        .refreshable { await load() }
        .task(id: typed) { await look() }
    }

    private func row(_ w: Wanted) -> some View {
        let here = w.found(in: library), asked = mine.first { $0.isSame(as: w.request) }
        return HStack(spacing: 14) {
            RequestCover(url: w.cover, series: w.kind == .series)
            VStack(alignment: .leading, spacing: 3) {
                Text(w.kind == .series ? tr("Serie \(w.title)") : w.title).font(.callout.weight(.medium)).foregroundStyle(Color.ink).lineLimit(3)
                Text([w.authors.first, w.year.map(String.init), w.kind == .series ? tr("toda la serie") : nil].compactMap { $0 }.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet)
            }
            Spacer(minLength: 0)
            if let here { NavigationLink(value: here) { Text(tr("Ya está")).font(.footnote.weight(.semibold)).foregroundStyle(Color.leaf) }.fixedSize() }
            else if let asked { Text(asked.status == .refused ? tr("No se pudo") : tr("Pedido")).font(.footnote.weight(.semibold)).foregroundStyle(Color.quiet) }
            else { Button(tr("Pedir")) { ask(w.request) }.buttonStyle(.quiet).padding(.horizontal, 12).background(Color.soft, in: Corners.pill).accessibilityLabel(tr("Pedir \(w.title)")) }
        }
        .padding(.vertical, 2)
    }
    /// The catalogue does not know everything.
    private var asIs: some View {
        let r = BookRequest(kind: .book, title: text, authors: [])
        return Group {
            if !mine.contains(where: { $0.isSame(as: r) }) { Button { ask(r) } label: { Label(tr("Pedir «\(text)» tal como está escrito"), systemImage: "plus").foregroundStyle(Color.ink).frame(minHeight: 40) } }
        }
    }

    private func ask(_ r: BookRequest) {
        Haptic.tap(); writing = false
        Task {
            do {
                if let done = try await model.api?.ask(r) { mine.removeAll { $0.id == done.id }; mine.insert(done, at: 0); Haptic.done(); model.say(tr("Pedido. Te avisaremos cuando llegue")) }
            } catch { model.say(model.message(error)) }
        }
    }
    private func withdraw(_ r: BookRequest) {
        mine.removeAll { $0.id == r.id }
        Task { do { try await model.api?.withdraw(r.id) } catch { model.say(model.message(error)); await load() } }
    }
    private func load() async {
        do { mine = try await model.api?.requests() ?? []; problem = "" } catch let e as APIError where e.status == 404 { unsupported = true } catch { if !Task.isCancelled { problem = model.message(error) } }
    }
    private func look() async {
        let t = text
        guard t.count >= 2 else { found = []; library = []; looking = false; searched = ""; return }
        looking = true
        // Apple allows some twenty questions a minute.
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled else { return }
        var q = Query(); q.text = t
        let asked = q
        async let there = try? Wanted.find(t), here = try? model.api?.books(asked, page: 0)
        let (w, b) = await (there ?? [], here)
        guard !Task.isCancelled else { return }
        library = b?.items ?? []; found = w; searched = t; looking = false
    }
}

struct RequestCover: View {
    let url: String?
    var series = false
    var body: some View {
        AsyncImage(url: url.flatMap(URL.init(string:))) { $0.resizable().scaledToFill() } placeholder: { Color.soft.overlay { Image(systemName: series ? "square.stack" : "book.closed").foregroundStyle(Color.quiet) } }
            .frame(width: 44, height: 66).clipShape(RoundedRectangle(cornerRadius: 4)).accessibilityHidden(true)
            .background(alignment: .topTrailing) { if series { RoundedRectangle(cornerRadius: 4).fill(Color.quiet.opacity(0.35)).frame(width: 44, height: 66).offset(x: 5, y: -4) } }
    }
}
struct RequestRow: View {
    let request: BookRequest
    private var state: String { request.status == .pending ? tr("Pendiente") : request.status == .done ? tr("Ya está") : tr("No se pudo") }
    var body: some View {
        let line = HStack(spacing: 14) {
            RequestCover(url: request.cover, series: request.kind == .series)
            VStack(alignment: .leading, spacing: 3) {
                Text(request.kind == .series ? tr("Serie \(request.title)") : request.title).font(.callout.weight(.medium)).foregroundStyle(Color.ink).lineLimit(3)
                Text(([request.authors.first, request.username.map { tr("lo pide \($0)") }] as [String?]).compactMap { $0 }.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet)
                if let r = request.reply, !r.isEmpty { Text(r).font(.footnote).foregroundStyle(Color.ink) }
            }
            Spacer(minLength: 0)
            Text(state).font(.footnote.weight(.semibold)).foregroundStyle(request.status == .done ? Color.leaf : Color.quiet)
        }.padding(.vertical, 2)
        if let id = request.bookId { NavigationLink(value: Book(id: id, title: request.title, authors: request.authors)) { line } } else { line }
    }
}

/// For whoever runs the server.
struct AllRequestsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var all: [BookRequest] = []
    @State private var ready = false
    @State private var problem = ""
    @State private var refusing: BookRequest?
    @State private var reply = ""
    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { await load() } }
            section(tr("Pendientes"), all.filter { $0.status == .pending })
            section(tr("Contestadas"), all.filter { $0.status != .pending })
        }
        .overlay { if ready, all.isEmpty { Blank(icon: "tray", title: tr("Nadie ha pedido nada")) } }
        .settles(on: all)
        .navigationTitle(tr("Peticiones"))
        .task { await load() }.refreshable { await load() }
        .alert(tr("¿Por qué no?"), isPresented: Binding<Bool>(get: { refusing != nil }, set: { if !$0 { refusing = nil } })) {
            TextField(tr("Explícalo, si quieres"), text: $reply)
            Button(tr("Contestar")) { if let r = refusing { answer(r, .refused, reply) } }
            Button(tr("Cancelar"), role: .cancel) {}
        }
    }
    @ViewBuilder private func section(_ name: String, _ list: [BookRequest]) -> some View {
        if !list.isEmpty {
            Section(name) {
                ForEach(list) { r in
                    Menu {
                        if r.status != .done { Button { answer(r, .done, nil) } label: { Label(tr("Ya está en la biblioteca"), systemImage: "checkmark") } }
                        if r.status != .refused { Button { reply = ""; refusing = r } label: { Label(tr("No se puede"), systemImage: "xmark") } }
                        if r.status != .pending { Button { answer(r, .pending, nil) } label: { Label(tr("Dejar pendiente"), systemImage: "clock") } }
                        Button { UIPasteboard.general.string = ([r.title] + r.authors).joined(separator: ", ") } label: { Label(tr("Copiar título y autor"), systemImage: "doc.on.doc") }
                    } label: { RequestRow(request: { var q = r; q.bookId = nil; return q }()) }
                }
            }
        }
    }
    private func answer(_ r: BookRequest, _ s: BookRequest.Status, _ text: String?) {
        Task { do { try await model.api?.answer(r.id, s, reply: text.flatMap { $0.isEmpty ? nil : $0 }); Haptic.done(); await load() } catch { problem = model.message(error) } }
    }
    private func load() async { do { all = try await model.api?.allRequests() ?? []; ready = true; problem = "" } catch { if !Task.isCancelled { problem = model.message(error) } } }
}

/// To someone else who reads from the same server.
struct RecommendSheet: View {
    let book: Book
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var people: [Person] = []
    @State private var chosen: Person?
    @State private var note = ""
    @State private var ready = false
    @State private var sending = false
    @State private var problem = ""
    var body: some View {
        NavigationStack {
            PageForm {
                Section { BookLine(book: book) }
                if ready, people.isEmpty { Text(tr("No hay nadie más en tu servidor.")).foregroundStyle(Color.quiet) }
                if !people.isEmpty {
                    Section(tr("¿A quién?")) {
                        ForEach(people) { p in
                            Button { chosen = p } label: { HStack { Text(p.username).foregroundStyle(Color.ink); Spacer(); if chosen == p { Image(systemName: "checkmark").foregroundStyle(Color.leaf) } }.contentShape(Rectangle()) }
                                .accessibilityAddTraits(chosen == p ? .isSelected : [])
                        }
                    }
                    Section { TextField(tr("Dile por qué, si quieres"), text: $note, axis: .vertical).lineLimit(1...5) }
                }
                if !problem.isEmpty { Wrong(text: problem) }
            }
            .settles(on: chosen).settles(on: people).settles(on: problem)
            .navigationTitle(tr("Recomendar")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button { send() } label: { DoingLabel(text: tr("Enviar"), state: sending ? .going : .nothing) }.disabled(chosen == nil || sending) }
            }
        }
        .presentationDetents([.medium, .large])
        .task { do { people = try await model.api?.people() ?? []; if people.count == 1 { chosen = people[0] }; ready = true } catch { problem = (error as? APIError)?.status == 404 ? tr("Tu servidor aún no lo admite.") : model.message(error) } }
    }
    private func send() {
        guard let p = chosen else { return }
        sending = true
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { sending = false }
            do { try await model.api?.recommend(book.id, to: p.id, note: text.isEmpty ? nil : String(text.prefix(500))); Haptic.done(); model.say(tr("Recomendado a \(p.username)")); dismiss() } catch { problem = model.message(error) }
        }
    }
}

/// What has happened in the library since the last time.
struct NoticesView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var notifier = Notifier.shared
    @AppStorage(Notifier.onKey) private var on = false
    @State private var refused = false
    @State private var unread: Set<String> = []
    @Environment(\.openURL) private var openURL
    private static let icons: [Notice.Kind: String] = [.recommendation: "person.2", .request: "tray.and.arrow.down", .report: "checkmark.bubble", .author: "person", .series: "square.stack"]
    var body: some View {
        PageList {
            Section {
                Toggle(tr("Avisarme con la app cerrada"), isOn: Binding<Bool>(get: { on }, set: { turn($0) })).toggleStyle(.soft)
            } footer: {
                if refused { Button(tr("Leer no tiene permiso para avisar. Abrir los Ajustes")) { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }.font(.footnote.weight(.semibold)) }
                else { Text(tr("Lo mira el propio dispositivo de vez en cuando, así que puede tardar unas horas.")) }
            }
            Section {
                ForEach(notifier.box.list) { n in
                    let row = HStack(alignment: .top, spacing: 14) {
                        Image(systemName: Self.icons[n.kind] ?? "bell").foregroundStyle(Color.leaf).frame(width: 26).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(n.title).font(.callout.weight(unread.contains(n.id) ? .semibold : .regular)).foregroundStyle(Color.ink)
                            Text(n.text).font(.footnote).foregroundStyle(Color.quiet)
                        }
                    }.padding(.vertical, 4)
                    Group { if let id = n.bookId { NavigationLink(value: Book(id: id, title: n.title)) { row } } else { row } }
                        .swipeActions { Button(tr("Quitar"), role: .destructive) { remove(n) } }
                }
            }
        }
        .overlay { if notifier.box.list.isEmpty { Blank(icon: "bell", title: tr("Nada nuevo"), text: tr("Aquí verás los libros nuevos de tus autores y series, lo que te recomienden y lo que pediste.")) } }
        .settles(on: notifier.box.list).settles(on: refused)
        .navigationTitle(tr("Avisos"))
        .refreshable { await model.lookForNews() }
        .onAppear { unread = Set(notifier.box.list.filter { !$0.read }.map(\.id)); notifier.readAll() }
    }
    private func remove(_ n: Notice) {
        notifier.remove(n.id)
        // Put away on every device.
        if n.kind == .recommendation { Task { try? await model.api?.putAway(String(n.id.dropFirst(2))) } }
    }
    private func turn(_ yes: Bool) {
        guard yes else { on = false; return }
        Task { on = await Notifier.allow(); refused = !on; Notifier.plan() }
    }
}
