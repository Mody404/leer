import LeerCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The page of a book as whoever runs the library sees it.
struct Managing: Hashable { let id: String }

/// What hangs from the account. Always by value: beside links that hold their screen, one by value goes back and opens the wrong one.
enum Office: Hashable {
    case link, password, admin, appearance, tongue, notices, backup, gestures, news
    case upload, books(BookFilter), users, invite, log, reports, requests, reviews, health, activity, devices, diagnosis
    @MainActor @ViewBuilder var view: some View {
        switch self {
        case .link: LinkDeviceView()
        case .password: PasswordView()
        case .admin: AdminView()
        case .appearance: AppearanceView()
        case .tongue: TongueView()
        case .notices: NoticesView()
        default: more
        }
    }
    @MainActor @ViewBuilder private var more: some View {
        switch self {
        case .backup: BackupView()
        case .gestures: GesturesView()
        case .news: NewsView()
        case .upload: UploadView()
        case .books(let f): ManagedBooksView(filter: f)
        case .users: UsersView()
        case .invite: InviteView()
        default: rest
        }
    }
    @MainActor @ViewBuilder private var rest: some View {
        switch self {
        case .log: LogView()
        case .reports: ReportsView()
        case .requests: AllRequestsView()
        case .reviews: AllReviewsView()
        case .health: HealthView()
        case .activity: ActivityView()
        case .devices: DevicesView()
        case .diagnosis: DiagnosisView()
        default: EmptyView()
        }
    }
}

extension BookFilter {
    var name: String {
        switch self {
        case .all: return tr("Todos"); case .sent: return tr("Subidos desde la app"); case .hidden: return tr("Retirados o por publicar"); case .edited: return tr("Editados")
        case .faults: return tr("Dañados"); case .repeated: return tr("Repetidos"); case .nocover: return tr("Sin portada"); case .noauthor: return tr("Sin autor"); case .missing: return tr("Ya no están en la carpeta")
        case .noabout: return tr("Sin resumen"); case .noyear: return tr("Sin año"); case .nocategory: return tr("Subidos sin categoría"); case .unread: return tr("Sin abrir por nadie")
        }
    }
}

/// Everything about running the library.
struct AdminView: View {
    @EnvironmentObject private var model: AppModel
    @State private var now: Overview?
    @State private var problem = ""
    @State private var old = false
    @State private var scanning = false
    @State private var backing = Doing.nothing
    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { await load() } }
            if old { Text(tr("Tu servidor es de una versión anterior: actualízalo para usar todo el panel.")).foregroundStyle(Color.quiet) }
            if let o = now { tiles(o); attention(o) }
            library
            people
            if let o = now { server(o) }
        }
        .settles(on: now)
        .onAppear { Desk.shared.set(nil) } // the list that was being gone through is left
        .navigationTitle(tr("Administración"))
        .refreshable { await load() }
        .task { // Follows the review while it goes on.
            while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(now?.check.running == true ? 2 : 60)) }
        }
    }
    private func tiles(_ o: Overview) -> some View {
        Section {
            // Four side by side or two and two, never three and a loose one.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: type.isAccessibilitySize ? 1 : width >= 600 ? 4 : 2), spacing: 12) {
                tile(o.books.written, o.books == 1 ? tr("libro") : tr("libros"), tr("\(o.epub.written) epub, \(o.pdf.written) PDF"))
                tile(o.users.written, o.users == 1 ? tr("usuario") : tr("usuarios"), tr("\(o.activeUsers) esta semana"))
                if o.secondsWeek > 0, o.secondsWeek < 3600 { tile(Format.duration(o.secondsWeek), tr("leídos esta semana"), tr("entre todos")) }
                else { tile("\(Int(o.secondsWeek / 3600).written) h", tr("leídas esta semana"), tr("entre todos")) }
                tile(Format.size(o.bytes), tr("ocupan los libros"), tr("quedan \(Format.size(o.freeBytes)) libres"))
            }
            .background { GeometryReader { g in Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { width = $0 } } }
            .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
        }
    }
    /// Only what waits for someone. The rest stays in its place, further down.
    private func attention(_ o: Overview) -> some View {
        let age = o.backupAge(today: Day.today()), stale = (age ?? 99) > 7, full = o.freeBytes < 5_000_000_000 // uploads stop with less than one
        return Section(tr("Por atender")) {
            if o.reports > 0 { row(tr("Avisos de libros"), "exclamationmark.bubble", o.reports, to: .reports) }
            if o.requests > 0 { row(tr("Peticiones de libros"), "text.badge.plus", o.requests, to: .requests) }
            if o.hidden > 0 { row(tr("Libros por publicar o retirados"), "eye.slash", o.hidden, to: .books(.hidden)) }
            if o.faults > 0 { row(tr("Libros dañados"), "exclamationmark.triangle", o.faults, to: .books(.faults)) }
            if full { Label(tr("Queda poco sitio en el servidor"), systemImage: "externaldrive.badge.exclamationmark").foregroundStyle(Color.danger) }
            if stale {
                Button { backup() } label: {
                    HStack {
                        Label(o.lastBackup == nil ? tr("No hay ninguna copia de seguridad") : tr("Hace más de una semana de la última copia"), systemImage: "clock.badge.exclamationmark").foregroundStyle(Color.danger)
                        Spacer(minLength: 8)
                        DoingLabel(text: tr("Hacer ahora"), state: backing).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink).fixedSize()
                    }
                }.disabled(backing != .nothing)
            }
            if o.reports + o.requests + o.hidden + o.faults == 0, !full, !stale { Label(tr("Todo al día"), systemImage: "checkmark").foregroundStyle(Color.quiet) }
        }
    }
    private var library: some View {
        Section(tr("Biblioteca")) {
            NavigationLink(value: Office.upload) { Label(tr("Subir libros"), systemImage: "square.and.arrow.up") }.disabled(old)
            NavigationLink(value: Office.books(.all)) { Label(tr("Todos los libros"), systemImage: "books.vertical") }.disabled(old)
            NavigationLink(value: Office.health) { Label(tr("Salud de la biblioteca"), systemImage: "stethoscope") }.disabled(old)
            Button { rescan() } label: { HStack { Label(tr("Buscar libros nuevos en la carpeta"), systemImage: "arrow.clockwise"); if scanning { Spacer(); ProgressView() } } }.disabled(scanning)
        }
    }
    private var people: some View {
        Section(tr("Personas")) {
            NavigationLink(value: Office.users) { Label(tr("Usuarios e invitaciones"), systemImage: "person.2") }
            if let o = now {
                if o.requests == 0 { row(tr("Peticiones de libros"), "text.badge.plus", 0, to: .requests) }
                if o.reports == 0 { row(tr("Avisos de libros"), "exclamationmark.bubble", 0, to: .reports) }
                row(tr("Reseñas publicadas"), "text.bubble", o.reviews, quiet: true, to: .reviews)
                NavigationLink(value: Office.activity) { Label(tr("Actividad"), systemImage: "chart.bar") }
            }
        }
    }
    private func server(_ o: Overview) -> some View {
        Section {
            Button { backup() } label: { HStack { Label(tr("Hacer una copia de seguridad"), systemImage: "externaldrive"); if backing == .going { Spacer(); ProgressView() } } }.disabled(backing != .nothing)
            NavigationLink(value: Office.log) { Label(tr("Registro de cambios"), systemImage: "list.bullet.rectangle") }
        } header: { Text(tr("Servidor")) } footer: { if let d = o.lastBackup { Text(tr("Última copia: \(DayBars.name(d))")) } }
    }
    private func tile(_ n: String, _ what: String, _ more: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(n).font(.title(.title2)).foregroundStyle(Color.ink).contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.7)
            Text(what).font(.subheadline).foregroundStyle(Color.ink)
            Text(more).font(.caption).foregroundStyle(Color.quiet)
        }.card().accessibilityElement(children: .combine)
    }
    /// Without a number when there is nothing.
    private func row(_ name: String, _ icon: String, _ n: Int, quiet: Bool = false, to: Office) -> some View {
        NavigationLink(value: to) {
            HStack {
                Label(name, systemImage: icon)
                if n > 0 { Spacer(); Text(n.written).font(.callout.weight(quiet ? .regular : .semibold)).monospacedDigit().contentTransition(.numericText()).foregroundStyle(quiet ? Color.quiet : Color.leaf) }
            }
        }
    }
    private func backup() {
        guard backing == .nothing, let api = model.api else { return }
        backing = .going
        Task {
            do { try await api.backupServer(); backing = .done; Haptic.done(); model.say(tr("Copia guardada")); try? await Task.sleep(for: .milliseconds(700)) } catch { model.say(model.message(error)) }
            backing = .nothing
            await load()
        }
    }
    private func rescan() {
        scanning = true
        Task {
            defer { scanning = false }
            do { if let r = try await model.api?.rescan() { model.say(tr("Nuevos: \(r.added). Cambiados: \(r.updated). Ya no están: \(r.missing).")); model.reload() } } catch { model.say(model.message(error)) }
            await load()
        }
    }
    private func load() async {
        do { now = try await model.api?.overview(); problem = ""; old = false } catch let e as APIError where e.status == 404 { old = true } catch { if !Task.isCancelled { problem = model.message(error) } }
    }
}

/// Everything that can be changed in a book.
struct ManagedBookView: View {
    let id: String
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var book: ManagedBook?
    @State private var title = ""
    @State private var authors = ""
    @State private var category = ""
    @State private var series = ""
    @State private var about = ""
    @State private var language = ""
    @State private var year = ""
    @State private var categories: [String] = []
    @State private var problem = ""
    @State private var busy = ""
    @State private var picture: PhotosPickerItem?
    @State private var choosingFile = false
    @State private var restoring = false
    @State private var erasing = false
    /// The one on screen, once gone on from the first.
    @State private var current: String?
    @State private var round: Round?
    @State private var saving = Doing.nothing
    @State private var moving = false
    @State private var leaving = false
    private var here: String { current ?? id }
    private var edit: BookEdit? { book.map { BookEdit(from: $0, title: title, authors: authors, category: category, series: series, description: about, language: language, year: year) } }
    private var changed: Bool { edit?.isEmpty == false }

    var body: some View {
        PageForm {
            if !problem.isEmpty { Wrong(text: problem) }
            if let b = book { about(b); fields; more(b) } else if problem.isEmpty { ProgressView().frame(maxWidth: .infinity) } else { Button(tr("Reintentar")) { problem = ""; Task { await load() } } }
        }
        .id(here) // the next one from its beginning
        .disabled(!busy.isEmpty || saving == .going || moving)
        .overlay { if !busy.isEmpty { ProgressView(busy).padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18)).transition(.opacity) } }
        .settles(on: busy).settles(on: problem)
        // What has been written is not lost by going back without noticing.
        .navigationBarBackButtonHidden(changed).interactiveDismissDisabled(changed || !busy.isEmpty)
        .navigationTitle(tr("Editar")).navigationBarTitleDisplayMode(.inline)
        .toolbar { tools }
        .task { await load() }
        .onChange(of: picture) { p in if let p { Task { await setCover(p) } } }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: Sender.kinds) { r in if case .success(let u) = r { Task { await replace(u) } } }
        .confirmationDialog(tr("¿Dejar el libro como estaba?"), isPresented: $restoring, titleVisibility: .visible) { Button(tr("Deshacer los cambios"), role: .destructive) { let n = here; work(tr("Deshaciendo…"), tr("Hecho")) { try await $0.restore(n) } } } message: { Text(tr("Vuelven sus datos, su portada y su archivo de antes.")) }
        .confirmationDialog(tr("¿Borrar «\(title)»?"), isPresented: $erasing, titleVisibility: .visible) { Button(tr("Borrar para siempre"), role: .destructive) { erase() } } message: { Text(tr("Se borran el archivo, sus reseñas y sus avisos. No se puede deshacer.")) }
    }
    @ToolbarContentBuilder private var tools: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if changed {
                Button(tr("Cancelar")) { leaving = true }
                    .confirmationDialog(tr("¿Salir sin guardar los cambios?"), isPresented: $leaving, titleVisibility: .visible) { Button(tr("Descartar los cambios"), role: .destructive) { dismiss() } }
            }
        }
        ToolbarItem(placement: .primaryAction) { Button { Task { await save() } } label: { DoingLabel(text: tr("Guardar"), state: saving) }.disabled(!changed) }
        ToolbarItemGroup(placement: .bottomBar) {
            if let round, let n = round.place(here), round.total > 1 {
                Button { go(-1) } label: { Image(systemName: "chevron.left").frame(minWidth: 44, minHeight: 44) }.disabled(n == 1 || moving).accessibilityLabel(tr("Libro anterior"))
                Spacer()
                Text(tr("\(n.written) de \(round.total.written)")).font(.footnote).lineLimit(1).fixedSize().monospacedDigit().foregroundStyle(Color.quiet).contentTransition(.numericText())
                Spacer()
                Button { go(1) } label: { Text(changed ? tr("Guardar y seguir") : tr("Siguiente")).fontWeight(.semibold) }.disabled(moving || (n == round.ids.count && !round.isShort))
            }
        }
    }
    @ViewBuilder private func about(_ b: ManagedBook) -> some View {
        Section {
            HStack(alignment: .top, spacing: 16) {
                Cover(book: b.book, width: 84)
                VStack(alignment: .leading, spacing: 8) {
                    Text([b.format == .epub ? "epub" : "PDF", b.sizeBytes.map { Format.size($0) }].compactMap { $0 }.joined(separator: ", ")).font(.subheadline)
                    Text(b.readers == 1 ? tr("1 persona lo ha abierto") : tr("\(b.readers) personas lo han abierto")).font(.footnote).foregroundStyle(Color.quiet)
                    if let f = b.fault { Label(f, systemImage: "exclamationmark.triangle").font(.footnote.weight(.medium)).foregroundStyle(Color.danger) }
                    PhotosPicker(selection: $picture, matching: .images) { Text(tr("Cambiar la portada")).font(.subheadline.weight(.semibold)) }.buttonStyle(.borderless)
                }
            }.padding(.vertical, 4)
        }
        if b.state == .hidden { Section { Button { change(BookEdit(hidden: false), tr("Publicado")) } label: { Label(tr("Publicar en la biblioteca"), systemImage: "eye") } } footer: { Text(tr("Ahora solo lo ven quienes administran.")) } }
        if b.reports > 0 { Section { NavigationLink(value: Office.reports) { Label(b.reports == 1 ? tr("Tiene 1 aviso") : tr("Tiene \(b.reports) avisos"), systemImage: "exclamationmark.bubble").foregroundStyle(Color.danger) } } }
    }
    @ViewBuilder private var fields: some View {
        Section(tr("Título")) { TextField(tr("Título"), text: $title, axis: .vertical) }
        Section { TextField(tr("Autores"), text: $authors, axis: .vertical).lineLimit(1...6) } header: { Text(tr("Autores")) } footer: { Text(tr("Uno en cada línea.")) }
        Section { TextField(tr("Serie"), text: $series) } header: { Text(tr("Serie")) } footer: { Text(tr("Con el número al final: «Bahía 2».")) }
        Section(tr("Categoría")) {
            HStack {
                TextField(tr("Categoría"), text: $category)
                Menu { ForEach(categories, id: \.self) { c in Button(c) { category = c } } } label: { Image(systemName: "chevron.up.chevron.down").frame(width: 36, height: 36) }.accessibilityLabel(tr("Elegir una categoría"))
            }
        }
        Section(tr("Datos")) {
            HStack { Text(tr("Año")); TextField(tr("Año"), text: $year).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing) }
            HStack { Text(tr("Idioma")); TextField("es", text: $language).textInputAutocapitalization(.never).multilineTextAlignment(.trailing) }
        }
        Section(tr("Resumen")) { TextField(tr("Resumen"), text: $about, axis: .vertical).lineLimit(3...16) }
    }
    private func more(_ b: ManagedBook) -> some View {
        Section {
            NavigationLink(value: b.book) { Label(tr("Ver su ficha"), systemImage: "book") }
            Button { choosingFile = true } label: { Label(tr("Cambiar el archivo"), systemImage: "arrow.triangle.2.circlepath") }
            if b.state == .visible { Button { change(BookEdit(hidden: true), tr("Retirado")) } label: { Label(tr("Retirar de la biblioteca"), systemImage: "eye.slash") } }
            if b.edited || b.newFile { Button { restoring = true } label: { Label(tr("Dejarlo como estaba"), systemImage: "arrow.uturn.backward") } }
            if b.sent { Button(role: .destructive) { erasing = true } label: { Label(tr("Borrar para siempre"), systemImage: "trash") } }
        } footer: { Text(tr("Al cambiar el archivo se conserva por dónde iba cada persona, aunque el sitio puede variar si el texto es otro. En la biblioteca es «\(b.path)».")) }
    }
    /// `keeping`: what was being written and is not saved yet stays.
    private func fill(_ b: ManagedBook, keeping: Bool = false) {
        let typed = keeping ? edit : nil
        book = b; title = b.title; authors = b.authors.joined(separator: "\n"); category = b.category; series = b.series ?? ""; about = b.description ?? ""; language = b.language ?? ""; year = b.year ?? ""
        if let t = typed {
            title = t.title ?? title; authors = t.authors?.joined(separator: "\n") ?? authors; category = t.category ?? category; series = t.series ?? series
            about = t.description ?? about; language = t.language ?? language; year = t.year ?? year
        }
        Covers.shared.hear(b.book)
        if b.state == .visible { model.remember(b.book) }
    }
    private func load() async {
        guard book == nil else { return }
        if round == nil, let r = Desk.shared.round, r.place(id) != nil { round = r }
        do { if let b = try await model.api?.managed(here) { fill(b) }; categories = (try? await model.api?.categories().map(\.name)) ?? [] } catch { if !Task.isCancelled { problem = model.message(error) } }
    }
    private func work(_ doing: String, _ done: String, keeping: Bool = false, _ what: @escaping (API) async throws -> ManagedBook) {
        guard let api = model.api else { return }
        busy = doing; problem = ""
        Task { defer { busy = "" }; do { fill(try await what(api), keeping: keeping); Haptic.done(); model.say(done); model.touched(here) } catch { problem = model.message(error) } }
    }
    /// Says whether it went well. With nothing to save, it does.
    @discardableResult private func save() async -> Bool {
        guard let api = model.api, let e = edit, !e.isEmpty else { return true }
        saving = .going; problem = ""
        do { fill(try await api.edit(here, e)) } catch { saving = .nothing; problem = model.message(error); return false }
        saving = .done
        Haptic.done(); model.say(tr("Guardado")); model.touched(here)
        Task { try? await Task.sleep(for: .seconds(1)); if saving == .done { saving = .nothing } }
        return true
    }
    /// To the next one of the list, or the one before, with this one saved.
    private func go(_ step: Int) {
        moving = true
        Task {
            defer { moving = false }
            guard await save(), let api = model.api else { return }
            if step > 0, round?.after(here) == nil { await askForMore() }
            guard let next = step > 0 ? round?.after(here) : round?.before(here) else { model.say(tr("No hay más en esta lista")); return }
            do {
                let b = try await api.managed(next)
                current = next; fill(b)
                UIAccessibility.post(notification: .screenChanged, argument: b.title)
            } catch let e as APIError where e.status == 404 { round?.remove(next); model.say(tr("Ese libro ya no está")) } catch { problem = model.message(error) }
        }
    }
    /// Those put right may have left the list since, and the rest moved up: looks from where it should be back to the start.
    private func askForMore() async {
        guard let r = round, r.isShort, let more = Desk.shared.more else { return }
        for page in stride(from: r.ids.count / 50, through: 0, by: -1) {
            guard let p = try? await more(page) else { return }
            let new = p.items.map(\.id).filter { r.place($0) == nil }
            if !new.isEmpty { round?.add(new); return }
        }
        round = Round(r.ids, total: 0) // there were no more
    }
    private func change(_ e: BookEdit, _ done: String) {
        // What was being written goes along with publishing.
        var all = edit ?? BookEdit(); if let h = e.hidden { all.hidden = h }
        let sent = all
        let n = here
        work(tr("Guardando…"), done) { try await $0.edit(n, sent) }
    }
    private func setCover(_ p: PhotosPickerItem) async {
        defer { picture = nil }
        guard let d = try? await p.loadTransferable(type: Data.self), let i = UIImage(data: d) else { problem = tr("Esa imagen no se puede usar"); return }
        // Photographs may weigh a lot, and the server does not know every kind.
        let k = min(1, 1500 / max(i.size.width, i.size.height)), size = CGSize(width: i.size.width * k, height: i.size.height * k)
        let format = UIGraphicsImageRendererFormat.default(); format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.88) { _ in i.draw(in: CGRect(origin: .zero, size: size)) }
        let n = here
        work(tr("Cambiando la portada…"), tr("Portada cambiada"), keeping: true) { try await $0.setCover(n, small) }
    }
    private func replace(_ u: URL) async {
        guard let api = model.api else { return }
        busy = tr("Enviando el archivo…"); problem = ""
        defer { busy = "" }
        do { fill(try JSONDecoder().decode(ManagedBook.self, from: try await Sender.send(u, api.replaceRequest(here)) { p in Task { @MainActor in if !busy.isEmpty { busy = p >= 1 ? tr("Revisándolo…") : "\(tr("Enviando el archivo…")) \(Format.percent(p))" } } }), keeping: true); Haptic.done(); model.say(tr("Archivo cambiado")); model.touched(here) } catch { problem = model.message(error) }
    }
    private func erase() {
        busy = tr("Borrando…")
        Task { defer { busy = "" }; do { try await model.api?.erase(here); Haptic.done(); model.say(tr("Borrado")); model.reload(); dismiss() } catch { problem = model.message(error) } }
    }
}

/// Sends a file to the server without loading it in memory.
enum Sender {
    static let kinds: [UTType] = [.epub, .pdf]
    static func send(_ file: URL, _ r: URLRequest, progress: @escaping @Sendable (Double) -> Void) async throws -> Data {
        let open = file.startAccessingSecurityScopedResource()
        defer { if open { file.stopAccessingSecurityScopedResource() } }
        let (data, response) = try await URLSession.shared.upload(for: r, fromFile: file, delegate: Watch(progress))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw API.failure(status, data) }
        return data
    }
    private final class Watch: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        let tell: @Sendable (Double) -> Void
        init(_ t: @escaping @Sendable (Double) -> Void) { tell = t }
        func urlSession(_ s: URLSession, task: URLSessionTask, didSendBodyData n: Int64, totalBytesSent sent: Int64, totalBytesExpectedToSend all: Int64) { if all > 0 { tell(Double(sent) / Double(all)) } }
    }
}

/// The books on their way to the server. They go on while other screens are looked at, and are still there on coming back.
@MainActor final class Uploads: ObservableObject {
    struct Item: Identifiable { let id = UUID(); let file: URL; var part = 0.0; var book: ManagedBook?; var similar: [ManagedBook] = []; var problem = "" }
    static let shared = Uploads()
    @Published private(set) var items: [Item] = []
    @Published private(set) var working = false
    var showing = false
    private var task: Task<Void, Never>?

    func add(_ files: [URL], _ model: AppModel) { items += files.map { Item(file: $0) }; run(model) }
    func again(_ id: UUID, _ model: AppModel) { set(id) { $0.problem = ""; $0.part = 0 }; run(model) }
    /// Someone else may sign in next.
    func leave() { task?.cancel(); task = nil; items = []; working = false; UIApplication.shared.isIdleTimerDisabled = false }

    private func set(_ id: UUID, _ f: (inout Item) -> Void) { if let n = items.firstIndex(where: { $0.id == id }) { f(&items[n]) } }
    /// So that one can be looked over after another. Only from its own screen: the others have their own list.
    private func share() { if showing { Desk.shared.set(Round(items.compactMap { $0.book?.id }, total: 0)) } }
    private func run(_ model: AppModel) {
        guard !working, let api = model.api else { return }
        working = true
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task {
            while !Task.isCancelled, let i = items.first(where: { $0.book == nil && $0.problem.isEmpty }) {
                do {
                    let d = try await Sender.send(i.file, api.sendRequest(name: i.file.lastPathComponent)) { p in Task { @MainActor in Uploads.shared.set(i.id) { $0.part = p } } }
                    let s = try JSONDecoder().decode(SentBook.self, from: d)
                    if Task.isCancelled { return }
                    set(i.id) { $0.book = s.book; $0.similar = s.similar }; share()
                } catch {
                    if Task.isCancelled { return }
                    let m = model.message(error); set(i.id) { $0.problem = m }
                }
            }
            if !Task.isCancelled { working = false; if model.reading == nil { UIApplication.shared.isIdleTimerDisabled = false } } // an open book decides that for itself
        }
    }
    /// They may have been changed or deleted in their own page.
    func refresh(_ model: AppModel) async {
        for i in items { guard let b = i.book else { continue }
            do { if let now = try await model.api?.managed(b.id) { set(i.id) { $0.book = now } } }
            catch let e as APIError where e.status == 404 { items.removeAll { $0.id == i.id } } catch {}
        }
        share()
    }
}

struct UploadView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var uploads = Uploads.shared
    @State private var choosing = false
    private var items: [Uploads.Item] { uploads.items }
    private var ready: [ManagedBook] { items.compactMap(\.book).filter { $0.state == .hidden } }
    var body: some View {
        PageList {
            Section { Button { choosing = true } label: { Label(tr("Elegir archivos"), systemImage: "doc.badge.plus") } } footer: { Text(tr("Libros en epub o PDF, de hasta 600 MB. Llegan ocultos: repásalos y publícalos. Mantén la app abierta mientras se envían.")) }
            if !items.isEmpty {
                Section {
                    ForEach(items) { i in
                        if let b = i.book {
                            NavigationLink(value: Managing(id: b.id)) {
                                VStack(alignment: .leading, spacing: 8) {
                                    ManagedRow(book: b)
                                    if let s = i.similar.first { Label(tr("Puede que ya esté: «\(s.title)»"), systemImage: "square.on.square").font(.footnote).foregroundStyle(Color.danger) }
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(i.file.lastPathComponent).font(.callout).lineLimit(2)
                                if i.problem.isEmpty { Meter(value: i.part); Text(i.part >= 1 ? tr("Revisándolo…") : i.part > 0 ? Format.percent(i.part) : tr("En espera")).font(.caption.monospacedDigit()).foregroundStyle(Color.quiet) }
                                else { HStack { Text(i.problem).font(.footnote).foregroundStyle(Color.danger); Spacer(); Button(tr("Reintentar")) { uploads.again(i.id, model) }.font(.footnote.weight(.semibold)).buttonStyle(.borderless) } }
                            }.padding(.vertical, 4)
                        }
                    }
                }
                if ready.count > 0, !uploads.working { Section { Button(ready.count == 1 ? tr("Publicar el libro") : tr("Publicar los \(ready.count)")) { publish() } } }
            }
        }
        .navigationTitle(tr("Subir libros")).navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $choosing, allowedContentTypes: Sender.kinds, allowsMultipleSelection: true) { r in
            if case .success(let files) = r { uploads.add(files, model) }
        }
        .settles(on: items.map(\.part)).settles(on: ready.count)
        .onAppear { uploads.showing = true; Task { await uploads.refresh(model) } }
        .onDisappear { uploads.showing = false }
    }
    private func publish() {
        let all = ready
        Task {
            do { for b in all { _ = try await model.api?.edit(b.id, BookEdit(hidden: false)) }; Haptic.done(); model.say(all.count == 1 ? tr("Publicado") : tr("Publicados")) } catch { model.say(model.message(error)) }
            await uploads.refresh(model); model.reload()
        }
    }
}

struct ReportsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var all: [Report] = []
    @State private var ready = false
    @State private var problem = ""
    @State private var answering: Report?
    @State private var as_: BookRequest.Status = .done
    @State private var reply = ""
    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { await load() } }
            section(tr("Pendientes"), all.filter { $0.status == .pending })
            section(tr("Contestados"), all.filter { $0.status != .pending })
        }
        .overlay { if ready, all.isEmpty { Blank(icon: "checkmark.circle", title: tr("Nadie ha avisado de nada")) } }
        .navigationTitle(tr("Avisos de libros")).navigationBarTitleDisplayMode(.inline)
        .settles(on: all)
        .onAppear { Desk.shared.set(nil) }
        .task { await load() }.refreshable { await load() }
        .alert(as_ == .done ? tr("Resuelto") : tr("No hace falta cambiarlo"), isPresented: Binding<Bool>(get: { answering != nil }, set: { if !$0 { answering = nil } })) {
            TextField(tr("Contesta algo, si quieres"), text: $reply)
            Button(tr("Enviar")) { if let r = answering { answer(r) } }
            Button(tr("Cancelar"), role: .cancel) {}
        }
    }
    @ViewBuilder private func section(_ name: String, _ list: [Report]) -> some View {
        if !list.isEmpty {
            Section(name) {
                ForEach(list) { r in
                    VStack(alignment: .leading, spacing: 10) {
                        if let b = r.book { NavigationLink(value: Managing(id: b.id)) { BookLine(book: b) } } else { Text(tr("Un libro que ya no está")).foregroundStyle(Color.quiet) }
                        Label(r.kind.name, systemImage: r.kind.icon).font(.subheadline.weight(.medium))
                        if let n = r.note { Text(n).font(.callout).foregroundStyle(Color.ink) }
                        Text(tr("De \(r.username ?? tr("alguien")), \(Date(timeIntervalSince1970: r.createdAt / 1000).formatted(.dateTime.day().month().year().locale(Language.locale)))")).font(.caption).foregroundStyle(Color.quiet)
                        if r.status == .pending {
                            HStack(spacing: 20) { Button(tr("Resuelto")) { start(r, .done) }; Button(tr("No hace falta")) { start(r, .refused) }.foregroundStyle(Color.quiet) }.font(.subheadline.weight(.semibold)).buttonStyle(.borderless).frame(minHeight: 36)
                        } else { Text(r.status == .done ? tr("Resuelto") : tr("Descartado")).font(.footnote.weight(.semibold)).foregroundStyle(r.status == .done ? Color.leaf : Color.quiet) }
                    }.padding(.vertical, 6)
                }
            }
        }
    }
    private func start(_ r: Report, _ s: BookRequest.Status) { as_ = s; reply = ""; answering = r }
    private func answer(_ r: Report) { let s = as_, t = reply; Task { do { try await model.api?.answerReport(r.id, s, reply: t.isEmpty ? nil : t); Haptic.done(); await load() } catch { problem = model.message(error) } } }
    private func load() async { do { all = try await model.api?.allReports() ?? []; ready = true; problem = "" } catch { if !Task.isCancelled { problem = model.message(error) } } }
}

struct AllReviewsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var all: [Review] = []
    @State private var ready = false
    @State private var problem = ""
    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { await load() } }
            ForEach(all) { r in
                VStack(alignment: .leading, spacing: 10) {
                    if let b = r.book { NavigationLink(value: b) { BookLine(book: b) } }
                    ReviewRow(review: r).opacity(r.removed == true ? 0.5 : 1)
                    if r.book != nil { Button(r.removed == true ? tr("Devolverla") : tr("Retirarla")) { take(r) }.font(.footnote.weight(.semibold)).buttonStyle(.borderless).frame(minHeight: 32) }
                }.padding(.vertical, 4)
            }
        }
        .overlay { if ready, all.isEmpty { Blank(icon: "text.bubble", title: tr("Aún no hay reseñas"), text: tr("Aparecen cuando alguien decide compartir su opinión de un libro.")) } }
        .navigationTitle(tr("Reseñas")).navigationBarTitleDisplayMode(.inline)
        .task { await load() }.refreshable { await load() }
    }
    private func take(_ r: Review) { Task { do { try await model.api?.takeDown(r, r.removed != true); Haptic.done(); await load() } catch { problem = model.message(error) } } }
    private func load() async { do { all = try await model.api?.allReviews() ?? []; ready = true; problem = "" } catch { if !Task.isCancelled { problem = model.message(error) } } }
}

extension LogLine {
    /// The server writes them down in Spanish.
    var name: String {
        switch action {
        case "Editar": return tr("Editar"); case "Retirar": return tr("Retirar"); case "Publicar": return tr("Publicar"); case "Subir": return tr("Subir"); case "Borrar": return tr("Borrar")
        case "Cambiar portada": return tr("Cambiar portada"); case "Cambiar archivo": return tr("Cambiar archivo"); case "Dejar como estaba": return tr("Dejar como estaba")
        case "Cambiar varios": return tr("Cambiar varios libros"); case "Deshacer varios": return tr("Deshacer un cambio en varios libros")
        case "Retirar reseña": return tr("Retirar reseña"); case "Devolver reseña": return tr("Devolver reseña")
        default: return people
        }
    }
    private var people: String {
        switch action {
        case "Contestar aviso": return tr("Contestar aviso"); case "Contestar petición": return tr("Contestar petición")
        case "Crear usuario": return tr("Crear usuario"); case "Borrar usuario": return tr("Borrar usuario"); case "Activar usuario": return tr("Activar usuario"); case "Desactivar usuario": return tr("Desactivar usuario")
        case "Hacer administrador": return tr("Hacer administrador"); case "Quitar administración": return tr("Quitar administración"); case "Cambiar contraseña": return tr("Cambiar contraseña")
        case "Revisar libros": return tr("Revisar libros"); case "Copia de seguridad": return tr("Copia de seguridad")
        default: return action
        }
    }
}

struct LogView: View {
    @EnvironmentObject private var model: AppModel
    @State private var lines: [LogLine] = []
    @State private var ready = false
    @State private var whole = false
    @State private var loading = false
    @State private var problem = ""
    @State private var text = ""
    private var shown: [LogLine] {
        let t = text.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? lines : lines.filter { l in [l.name, l.detail, l.username ?? ""].contains { $0.localizedStandardContains(t) } }
    }
    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { await load() } }
            ForEach(shown) { l in
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.detail.isEmpty ? l.name : "\(l.name): \(l.detail)").font(.callout)
                    Text("\(l.username ?? tr("Una cuenta borrada")), \(Date(timeIntervalSince1970: l.at / 1000).formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: Language.locale)))").font(.caption).foregroundStyle(Color.quiet)
                }.accessibilityElement(children: .combine)
            }
            if ready, !whole { Button { Task { await earlier() } } label: { DoingLabel(text: tr("Ver los anteriores"), state: loading ? .going : .nothing) }.disabled(loading) }
        }
        .overlay { if ready, lines.isEmpty { Blank(icon: "list.bullet.rectangle", title: tr("Aún no hay cambios")) } }
        .searchable(text: $text, prompt: tr("Libro, persona o cambio")).autocorrectionDisabled()
        .navigationTitle(tr("Registro de cambios")).navigationBarTitleDisplayMode(.inline)
        .task { if !ready { await load() } }.refreshable { await load() }
    }
    private func load() async { do { lines = try await model.api?.log() ?? []; whole = lines.count < 200; ready = true; problem = "" } catch { if !Task.isCancelled { problem = model.message(error) } } }
    private func earlier() async {
        guard let last = lines.last, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let more = try await model.api?.log(before: last.id) ?? []
            // An earlier server answers with the same ones again.
            let new = more.filter { $0.id < last.id }
            lines += new; whole = new.count < 200
        } catch { model.say(model.message(error)) }
    }
}
