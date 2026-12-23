import LeerCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The page of a book as whoever runs the library sees it.
struct Managing: Hashable { let id: String }

/// What hangs from the account. Always by value: beside links that hold their screen, one by value goes back and opens the wrong one.
enum Office: Hashable {
    case link, password, admin, appearance, tongue, notices, backup, gestures, news
    case upload, books(BookFilter), users, invite, log, reports, requests, reviews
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
        default: EmptyView()
        }
    }
}

extension BookFilter {
    var name: String {
        switch self {
        case .all: return tr("Todos"); case .sent: return tr("Subidos desde la app"); case .hidden: return tr("Retirados o por publicar"); case .edited: return tr("Editados")
        case .faults: return tr("Dañados"); case .repeated: return tr("Repetidos"); case .nocover: return tr("Sin portada"); case .noauthor: return tr("Sin autor"); case .missing: return tr("Ya no están en la carpeta")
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
    @State private var backing = false

    private func size(_ b: Double) -> String { ByteCountFormatter.string(fromByteCount: Int64(b), countStyle: .file) }

    var body: some View {
        List {
            if !problem.isEmpty { Trouble(text: problem) { await load() } }
            if old { Text(tr("Tu servidor es de una versión anterior: actualízalo para usar todo el panel.")).foregroundStyle(Color.quiet) }
            if let o = now {
                Section {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 12)], spacing: 12) {
                        tile(o.books.formatted(), tr("libros"), tr("\(o.epub.formatted()) epub, \(o.pdf.formatted()) PDF"))
                        tile(o.users.formatted(), o.users == 1 ? tr("usuario") : tr("usuarios"), tr("\(o.activeUsers) esta semana"))
                        tile("\(Int(o.secondsWeek / 3600)) h", tr("leídas esta semana"), tr("entre todos"))
                        tile(size(o.bytes), tr("ocupan los libros"), tr("quedan \(size(o.freeBytes)) libres"))
                    }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                Section(tr("Por atender")) {
                    row(tr("Avisos de libros"), "exclamationmark.bubble", o.reports, to: .reports)
                    row(tr("Peticiones de libros"), "text.badge.plus", o.requests, to: .requests)
                    row(tr("Libros por publicar o retirados"), "eye.slash", o.hidden, to: .books(.hidden))
                    row(tr("Libros dañados"), "exclamationmark.triangle", o.faults, to: .books(.faults))
                }
            }
            Section(tr("Biblioteca")) {
                NavigationLink(value: Office.upload) { Label(tr("Subir libros"), systemImage: "square.and.arrow.up") }.disabled(old)
                NavigationLink(value: Office.books(.all)) { Label(tr("Todos los libros"), systemImage: "books.vertical") }.disabled(old)
                if let o = now {
                    row(tr("Sin portada"), "photo", o.noCover, quiet: true, to: .books(.nocover))
                    row(tr("Editados"), "pencil", o.edited, quiet: true, to: .books(.edited))
                    NavigationLink(value: Office.books(.repeated)) { Label(tr("Repetidos"), systemImage: "square.on.square") }
                }
                Button { rescan() } label: { HStack { Label(tr("Buscar libros nuevos en la carpeta"), systemImage: "arrow.clockwise"); if scanning { Spacer(); ProgressView() } } }.disabled(scanning)
                if let c = now?.check {
                    if c.running {
                        VStack(alignment: .leading, spacing: 8) { Text(tr("Revisando \(c.done.formatted()) de \(c.total.formatted())")).font(.callout); Meter(value: c.total > 0 ? Double(c.done) / Double(c.total) : 0) }.padding(.vertical, 4)
                    } else { Button { act(tr("Revisando los libros")) { try await $0.checkBooks() } } label: { Label(tr("Revisar si hay libros dañados"), systemImage: "stethoscope") } }
                }
            }
            Section(tr("Personas")) {
                NavigationLink(value: Office.users) { Label(tr("Usuarios e invitaciones"), systemImage: "person.2") }
                if let o = now { row(tr("Reseñas publicadas"), "text.bubble", o.reviews, quiet: true, to: .reviews) }
            }
            if let o = now {
                if !o.popular.isEmpty { Section(tr("Lo más leído este mes")) { ForEach(o.popular, id: \.book.id) { p in NavigationLink(value: p.book) { BookLine(book: p.book, detail: p.readers == 1 ? tr("1 lector") : tr("\(p.readers) lectores")) } } } }
                Section(tr("Servidor")) {
                    Button { backing = true; act(tr("Copia guardada")) { try await $0.backupServer() } } label: { HStack { Label(tr("Hacer una copia de seguridad"), systemImage: "externaldrive"); if backing { Spacer(); ProgressView() } } }.disabled(backing)
                    if let d = o.lastBackup { LabeledContent(tr("Última copia"), value: d) }
                    NavigationLink(value: Office.log) { Label(tr("Registro de cambios"), systemImage: "list.bullet.rectangle") }
                }
            }
        }
        .navigationTitle(tr("Administración"))
        .refreshable { await load() }
        .task { // Follows the review while it goes on.
            while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(now?.check.running == true ? 2 : 60)) }
        }
    }
    private func tile(_ n: String, _ what: String, _ more: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(n).font(.title(.title2)).foregroundStyle(Color.ink); Text(what).font(.subheadline).foregroundStyle(Color.ink); Text(more).font(.caption).foregroundStyle(Color.quiet) }
            .frame(maxWidth: .infinity, alignment: .leading).padding(14).background(Color.surface, in: RoundedRectangle(cornerRadius: Appearance.shared.corners.block)).accessibilityElement(children: .combine)
    }
    private func row(_ name: String, _ icon: String, _ n: Int, quiet: Bool = false, to: Office) -> some View {
        NavigationLink(value: to) {
            HStack { Label(name, systemImage: icon); Spacer(); Text(n.formatted()).font(.callout.weight(n > 0 && !quiet ? .semibold : .regular)).monospacedDigit().foregroundStyle(n > 0 && !quiet ? Color.leaf : Color.quiet) }
        }
    }
    private func act(_ done: String, _ work: @escaping (API) async throws -> Void) {
        Task { defer { backing = false }; do { if let api = model.api { try await work(api); Haptic.done(); model.say(done) } } catch { model.say(model.message(error)) }; await load() }
    }
    private func rescan() {
        scanning = true
        Task {
            defer { scanning = false }
            do { if let r = try await model.api?.rescan() { model.say(tr("\(r.added) nuevos, \(r.updated) cambiados, \(r.missing) que ya no están")); model.reload() } } catch { model.say(model.message(error)) }
            await load()
        }
    }
    private func load() async {
        do { now = try await model.api?.overview(); problem = ""; old = false } catch let e as APIError where e.status == 404 { old = true } catch { if !Task.isCancelled { problem = model.message(error) } }
    }
}

struct ManagedBooksView: View {
    @State var filter: BookFilter
    @EnvironmentObject private var model: AppModel
    @State private var text = ""
    @State private var items: [ManagedBook] = []
    @State private var total: Int?
    @State private var page = 0
    @State private var loading = false
    @State private var problem = ""
    private var asked: String { filter.rawValue + "|" + text }
    var body: some View {
        List {
            if !problem.isEmpty { Trouble(text: problem) { await load(0) } }
            if let total { Text(total == 1 ? tr("1 libro") : tr("\(total.formatted()) libros")).font(.footnote).foregroundStyle(Color.quiet).listRowBackground(Color.clear) }
            ForEach(items) { b in
                NavigationLink(value: Managing(id: b.id)) { ManagedRow(book: b) }
                    .onAppear { if b.id == items.last?.id, items.count < total ?? 0 { Task { await load(page + 1) } } }
            }
            if loading { ProgressView().frame(maxWidth: .infinity) }
        }
        .overlay { if total == 0 { Blank(icon: "checkmark.circle", title: tr("No hay ninguno")) } }
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Título, autor o serie")).autocorrectionDisabled()
        .navigationTitle(filter.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { Menu { Picker(tr("Mostrar"), selection: $filter) { ForEach(BookFilter.allCases, id: \.self) { Text($0.name).tag($0) } } } label: { Image(systemName: "line.3.horizontal.decrease.circle") }.accessibilityLabel(tr("Filtrar")) }
        .task(id: asked + "|\(model.changes)") { if !text.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }; if !Task.isCancelled { await load(0) } }
        .refreshable { await load(0) }
    }
    private func load(_ n: Int) async {
        if loading, n > 0 { return }
        let what = asked
        loading = true
        defer { loading = false }
        do {
            guard let p = try await model.api?.managed(filter, text: text, page: n), what == asked else { return }
            items = n == 0 ? p.items : items + p.items.filter { b in !items.contains { $0.id == b.id } }
            total = p.total; page = n; problem = ""
        } catch { if !Task.isCancelled { problem = model.message(error) } }
    }
}
private struct ManagedRow: View {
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
                if !marks.isEmpty { Text(marks).font(.caption.weight(.medium)).foregroundStyle(book.fault == nil && book.reports == 0 ? Color.leaf : .red).lineLimit(2) }
            }
        }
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
    private var edit: BookEdit? { book.map { BookEdit(from: $0, title: title, authors: authors, category: category, series: series, description: about, language: language, year: year) } }

    var body: some View {
        Form {
            if !problem.isEmpty { Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(.red) }
            if let b = book {
                Section {
                    HStack(alignment: .top, spacing: 16) {
                        Cover(book: b.book, width: 84)
                        VStack(alignment: .leading, spacing: 8) {
                            Text([b.format == .epub ? "epub" : "PDF", b.sizeBytes.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) }].compactMap { $0 }.joined(separator: ", ")).font(.subheadline)
                            Text(b.readers == 1 ? tr("1 persona lo ha abierto") : tr("\(b.readers) personas lo han abierto")).font(.footnote).foregroundStyle(Color.quiet)
                            if let f = b.fault { Label(f, systemImage: "exclamationmark.triangle").font(.footnote.weight(.medium)).foregroundStyle(.red) }
                            PhotosPicker(selection: $picture, matching: .images) { Text(tr("Cambiar la portada")).font(.subheadline.weight(.semibold)) }.buttonStyle(.borderless)
                        }
                    }.padding(.vertical, 4)
                }
                if b.state == .hidden { Section { Button { change(BookEdit(hidden: false), tr("Publicado")) } label: { Label(tr("Publicar en la biblioteca"), systemImage: "eye") } } footer: { Text(tr("Ahora solo lo ven quienes administran.")) } }
                if b.reports > 0 { Section { NavigationLink(value: Office.reports) { Label(b.reports == 1 ? tr("Tiene 1 aviso") : tr("Tiene \(b.reports) avisos"), systemImage: "exclamationmark.bubble").foregroundStyle(.red) } } }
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
                Section {
                    NavigationLink(value: b.book) { Label(tr("Ver su ficha"), systemImage: "book") }
                    Button { choosingFile = true } label: { Label(tr("Cambiar el archivo"), systemImage: "arrow.triangle.2.circlepath") }
                    if b.state == .visible { Button { change(BookEdit(hidden: true), tr("Retirado")) } label: { Label(tr("Retirar de la biblioteca"), systemImage: "eye.slash") } }
                    if b.edited || b.newFile { Button { restoring = true } label: { Label(tr("Dejarlo como estaba"), systemImage: "arrow.uturn.backward") } }
                    if b.sent { Button(role: .destructive) { erasing = true } label: { Label(tr("Borrar para siempre"), systemImage: "trash") } }
                } footer: { Text(tr("Al cambiar el archivo se conserva por dónde iba cada persona, aunque el sitio puede variar si el texto es otro. En la biblioteca es «\(b.path)».")) }
            } else if problem.isEmpty { ProgressView().frame(maxWidth: .infinity) }
        }
        .disabled(!busy.isEmpty)
        .overlay { if !busy.isEmpty { ProgressView(busy).padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18)) } }
        .navigationTitle(tr("Editar")).navigationBarTitleDisplayMode(.inline)
        .toolbar { Button(tr("Guardar")) { if let edit { change(edit, tr("Guardado")) } }.disabled(edit?.isEmpty ?? true) }
        .task { await load() }
        .onChange(of: picture) { p in if let p { Task { await setCover(p) } } }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: Sender.kinds) { r in if case .success(let u) = r { Task { await replace(u) } } }
        .confirmationDialog(tr("¿Dejar el libro como estaba?"), isPresented: $restoring, titleVisibility: .visible) { Button(tr("Deshacer los cambios"), role: .destructive) { work(tr("Deshaciendo…"), tr("Hecho")) { try await $0.restore(id) } } } message: { Text(tr("Vuelven sus datos, su portada y su archivo de antes.")) }
        .confirmationDialog(tr("¿Borrar «\(title)»?"), isPresented: $erasing, titleVisibility: .visible) { Button(tr("Borrar para siempre"), role: .destructive) { erase() } } message: { Text(tr("Se borran el archivo, sus reseñas y sus avisos. No se puede deshacer.")) }
    }
    private func fill(_ b: ManagedBook) {
        book = b; title = b.title; authors = b.authors.joined(separator: "\n"); category = b.category; series = b.series ?? ""; about = b.description ?? ""; language = b.language ?? ""; year = b.year ?? ""
        Covers.shared.hear(b.book)
        if b.state == .visible { model.remember(b.book) }
    }
    private func load() async {
        guard book == nil else { return }
        do { if let b = try await model.api?.managed(id) { fill(b) }; categories = (try? await model.api?.categories().map(\.name)) ?? [] } catch { if !Task.isCancelled { problem = model.message(error) } }
    }
    private func work(_ doing: String, _ done: String, _ what: @escaping (API) async throws -> ManagedBook) {
        guard let api = model.api else { return }
        busy = doing; problem = ""
        Task { defer { busy = "" }; do { fill(try await what(api)); Haptic.done(); model.say(done); model.touched(id) } catch { problem = model.message(error) } }
    }
    private func change(_ e: BookEdit, _ done: String) {
        // What was being written goes along with publishing.
        var all = edit ?? BookEdit(); if let h = e.hidden { all.hidden = h }
        let sent = all
        work(tr("Guardando…"), done) { try await $0.edit(id, sent) }
    }
    private func setCover(_ p: PhotosPickerItem) async {
        defer { picture = nil }
        guard let d = try? await p.loadTransferable(type: Data.self), let i = UIImage(data: d) else { problem = tr("Esa imagen no se puede usar"); return }
        // Photographs may weigh a lot, and the server does not know every kind.
        let k = min(1, 1500 / max(i.size.width, i.size.height)), size = CGSize(width: i.size.width * k, height: i.size.height * k)
        let format = UIGraphicsImageRendererFormat.default(); format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.88) { _ in i.draw(in: CGRect(origin: .zero, size: size)) }
        work(tr("Cambiando la portada…"), tr("Portada cambiada")) { try await $0.setCover(id, small) }
    }
    private func replace(_ u: URL) async {
        guard let api = model.api else { return }
        busy = tr("Enviando el archivo…"); problem = ""
        defer { busy = "" }
        do { fill(try JSONDecoder().decode(ManagedBook.self, from: try await Sender.send(u, api.replaceRequest(id)) { _ in })); Haptic.done(); model.say(tr("Archivo cambiado")); model.touched(id) } catch { problem = model.message(error) }
    }
    private func erase() {
        busy = tr("Borrando…")
        Task { defer { busy = "" }; do { try await model.api?.erase(id); Haptic.done(); model.say(tr("Borrado")); model.reload(); dismiss() } catch { problem = model.message(error) } }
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

struct UploadView: View {
    @EnvironmentObject private var model: AppModel
    private struct Item: Identifiable { let id = UUID(); let file: URL; var part = 0.0; var book: ManagedBook?; var similar: [ManagedBook] = []; var problem = "" }
    @State private var items: [Item] = []
    @State private var choosing = false
    @State private var working = false
    private var ready: [ManagedBook] { items.compactMap(\.book).filter { $0.state == .hidden } }
    var body: some View {
        List {
            Section { Button { choosing = true } label: { Label(tr("Elegir archivos"), systemImage: "doc.badge.plus") } } footer: { Text(tr("Libros en epub o PDF, de hasta 600 MB. Llegan ocultos: repásalos y publícalos. Mantén la app abierta mientras se envían.")) }
            if !items.isEmpty {
                Section {
                    ForEach(items) { i in
                        if let b = i.book {
                            NavigationLink(value: Managing(id: b.id)) {
                                VStack(alignment: .leading, spacing: 8) {
                                    ManagedRow(book: b)
                                    if let s = i.similar.first { Label(tr("Puede que ya esté: «\(s.title)»"), systemImage: "square.on.square").font(.footnote).foregroundStyle(.red) }
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(i.file.lastPathComponent).font(.callout).lineLimit(2)
                                if i.problem.isEmpty { Meter(value: i.part); Text(i.part >= 1 ? tr("Revisándolo…") : i.part > 0 ? "\(Int(i.part * 100)) %" : tr("En espera")).font(.caption.monospacedDigit()).foregroundStyle(Color.quiet) }
                                else { HStack { Text(i.problem).font(.footnote).foregroundStyle(.red); Spacer(); Button(tr("Reintentar")) { again(i.id) }.font(.footnote.weight(.semibold)).buttonStyle(.borderless) } }
                            }.padding(.vertical, 4)
                        }
                    }
                }
                if ready.count > 0, !working { Section { Button(ready.count == 1 ? tr("Publicar el libro") : tr("Publicar los \(ready.count)")) { publish() } } }
            }
        }
        .navigationTitle(tr("Subir libros")).navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $choosing, allowedContentTypes: Sender.kinds, allowsMultipleSelection: true) { r in
            if case .success(let files) = r { items += files.map { Item(file: $0) }; run() }
        }
        .onAppear { Task { await refresh() } }
    }
    private func again(_ id: UUID) { if let n = items.firstIndex(where: { $0.id == id }) { items[n].problem = ""; items[n].part = 0; run() } }
    private func run() {
        guard !working, let api = model.api else { return }
        working = true
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            defer { working = false; UIApplication.shared.isIdleTimerDisabled = false }
            while let i = items.first(where: { $0.book == nil && $0.problem.isEmpty }) {
                func set(_ f: (inout Item) -> Void) { if let n = items.firstIndex(where: { $0.id == i.id }) { f(&items[n]) } }
                do {
                    let d = try await Sender.send(i.file, api.sendRequest(name: i.file.lastPathComponent)) { p in Task { @MainActor in set { $0.part = p } } }
                    let s = try JSONDecoder().decode(SentBook.self, from: d)
                    set { $0.book = s.book; $0.similar = s.similar }
                } catch { let m = model.message(error); set { $0.problem = m } }
            }
        }
    }
    /// They may have been changed or deleted in their own page.
    private func refresh() async {
        for i in items { guard let b = i.book else { continue }
            do { if let now = try await model.api?.managed(b.id), let n = items.firstIndex(where: { $0.id == i.id }) { items[n].book = now } }
            catch let e as APIError where e.status == 404 { items.removeAll { $0.id == i.id } } catch {}
        }
    }
    private func publish() {
        let all = ready
        Task {
            do { for b in all { _ = try await model.api?.edit(b.id, BookEdit(hidden: false)) }; Haptic.done(); model.say(all.count == 1 ? tr("Publicado") : tr("Publicados")) } catch { model.say(model.message(error)) }
            await refresh(); model.reload()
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
        List {
            if !problem.isEmpty { Trouble(text: problem) { await load() } }
            section(tr("Pendientes"), all.filter { $0.status == .pending })
            section(tr("Contestados"), all.filter { $0.status != .pending })
        }
        .overlay { if ready, all.isEmpty { Blank(icon: "checkmark.circle", title: tr("Nadie ha avisado de nada")) } }
        .navigationTitle(tr("Avisos de libros")).navigationBarTitleDisplayMode(.inline)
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
                        Text(tr("De \(r.username ?? tr("alguien")), \(Date(timeIntervalSince1970: r.createdAt / 1000).formatted(.dateTime.day().month().year()))")).font(.caption).foregroundStyle(Color.quiet)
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
        List {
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

struct LogView: View {
    @EnvironmentObject private var model: AppModel
    @State private var lines: [LogLine] = []
    @State private var ready = false
    var body: some View {
        List(lines) { l in
            VStack(alignment: .leading, spacing: 2) {
                Text(l.detail.isEmpty ? l.action : "\(l.action): \(l.detail)").font(.callout)
                Text("\(l.username ?? tr("Una cuenta borrada")), \(Date(timeIntervalSince1970: l.at / 1000).formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(Color.quiet)
            }
        }
        .overlay { if ready, lines.isEmpty { Blank(icon: "list.bullet.rectangle", title: tr("Aún no hay cambios")) } }
        .navigationTitle(tr("Registro de cambios")).navigationBarTitleDisplayMode(.inline)
        .task { lines = (try? await model.api?.log()) ?? []; ready = true }
    }
}
