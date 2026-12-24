import LeerCore
import SwiftUI

/// Asking for what is missing and telling of what is wrong, and how both are going.
struct RequestsView: View {
    enum Shown: Hashable { case asked, told }
    @EnvironmentObject private var model: AppModel
    @State var typed = ""
    @State private var found: [Wanted] = []
    @State private var library: [Book] = []
    @State private var mine: [BookRequest] = []
    @State private var told: [Report] = []
    @State private var shown = Shown.asked
    @State private var opened: BookRequest?
    @State private var looking = false
    @State private var searched = ""
    @State private var problem = ""
    @State private var unsupported = false
    /// The catalogue did not answer, which is not the same as not having it.
    @State private var missed = false
    @Environment(\.dynamicTypeSize) private var letters
    @State private var sending: Set<String> = []
    @FocusState private var writing: Bool
    private var text: String { typed.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if unsupported { Blank(icon: "tray", title: tr("Tu servidor aún no admite peticiones"), text: tr("Hay que actualizarlo.")) } else {
                    box
                    if !problem.isEmpty { Trouble(text: problem) { await load() } }
                    if text.isEmpty { doors; states } else { results }
                }
            }
            .frame(maxWidth: 680).padding(.horizontal, 20).padding(.vertical, 16).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Color.page)
        .settles(on: found).settles(on: mine).settles(on: shown)
        .navigationTitle(tr("Pedir y avisar")).navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .task(id: typed) { await look() }
        .onChange(of: model.reporting?.id) { id in if id == nil { Task { await load() } } }
        .sheet(item: $opened) { r in RequestSheet(request: r) { ask($0) }.environmentObject(model).tint(Color.ink).onPaper() }
    }

    // MARK: Looking for it

    private var box: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet).accessibilityHidden(true)
            TextField(tr("Título, autor o serie"), text: $typed).focused($writing).autocorrectionDisabled().submitLabel(.search).frame(minHeight: 52)
            if looking { ProgressView() } else if !typed.isEmpty {
                Button { typed = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.quiet).frame(width: 44, height: 44) }.buttonStyle(.plain).accessibilityLabel(tr("Borrar lo escrito"))
            }
        }
        .padding(.leading, 16).padding(.trailing, 6).background(Color.surface, in: RoundedRectangle(cornerRadius: Appearance.shared.corners.block, style: .continuous))
        .onTapGesture { writing = true }
    }
    @ViewBuilder private var results: some View {
        let sagas = found.filter { $0.kind == .series }, books = found.filter { $0.kind == .book }
        if !sagas.isEmpty { block(tr("Series"), Array(sagas.prefix(3))) }
        if !books.isEmpty { block(tr("Libros"), Array(books.prefix(12))) }
        if searched == text, !looking { asIs }
        Text(tr("Los nombres vienen de Apple Books, que solo recibe lo que escribes.")).font(.footnote).foregroundStyle(Color.quiet)
    }
    private func block(_ name: String, _ list: [Wanted]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Heading(title: name)
            VStack(spacing: 0) { ForEach(list) { w in row(w); if w.id != list.last?.id { Divider().padding(.leading, 74) } } }.card()
        }
    }
    private func row(_ w: Wanted) -> some View {
        let here = w.found(in: library), asked = mine.first { $0.isSame(as: w.request) }
        return HStack(spacing: 14) {
            Button { writing = false; if here == nil, asked == nil { opened = w.request } } label: {
                HStack(spacing: 14) {
                    RequestCover(url: w.cover, series: w.kind == .series, width: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(w.title).font(.callout.weight(.medium)).foregroundStyle(Color.ink).lineLimit(3)
                        Text([w.authors.first, w.year.map(String.init)].compactMap { $0 }.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet)
                        if w.kind == .series { Text(tr("Toda la serie")).font(.footnote.weight(.medium)).foregroundStyle(Color.leaf) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(Pressed())
            if let here { NavigationLink(value: here) { Text(tr("Abrir")).font(.footnote.weight(.semibold)).foregroundStyle(Color.leaf).frame(minWidth: 44, minHeight: 44) } }
            else if let asked { StateTag(status: asked.status, pending: tr("Pedido")) }
            else {
                Button { ask(w.request) } label: { Text(tr("Pedir")).font(.footnote.weight(.semibold)).foregroundStyle(Color.ink).padding(.horizontal, 16).frame(minHeight: 44).background(Color.soft, in: Corners.pill) }
                    .buttonStyle(Pressed()).disabled(sending.contains(w.request.title)).accessibilityLabel(tr("Pedir \(w.title)"))
            }
        }
        .padding(.vertical, 8)
    }
    /// The catalogue does not know everything.
    @ViewBuilder private var asIs: some View {
        let r = BookRequest(kind: .book, title: text, authors: [])
        if !mine.contains(where: { $0.isSame(as: r) }) {
            VStack(alignment: .leading, spacing: 12) {
                Text(missed ? tr("No se ha podido mirar en el catálogo, pero puedes pedirlo igual.") : found.isEmpty ? tr("No sale en el catálogo, pero puedes pedirlo igual.") : tr("¿No es ninguno de estos?")).font(.subheadline).foregroundStyle(Color.quiet)
                Button { writing = false; opened = r } label: { Label(tr("Pedir «\(text)»"), systemImage: "plus").frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true))
            }.card()
        }
    }

    // MARK: What there is to do, and how it is going

    private var doors: some View {
        // Two and no more: with room for three, on an iPad, there was a hole beside them.
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: letters.isAccessibilitySize ? 1 : 2), spacing: 12) {
            NavigationLink(value: Room.gaps) { door("square.stack.3d.down.right", tr("Series incompletas"), tr("Los tomos que faltan")) }
            NavigationLink(value: Room.reportPick) { door("exclamationmark.bubble", tr("Avisar de un libro"), tr("Roto, equivocado o con datos mal")) }
        }.buttonStyle(Pressed())
    }
    private func door(_ icon: String, _ name: String, _ about: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).font(.title2.weight(.light)).foregroundStyle(Color.leaf).frame(minHeight: 30).accessibilityHidden(true)
            Text(name).font(.callout.weight(.semibold)).foregroundStyle(Color.ink)
            Text(about).font(.footnote).foregroundStyle(Color.quiet)
            Spacer(minLength: 0)
        }.multilineTextAlignment(.leading).card(tall: true)
    }
    @ViewBuilder private var states: some View {
        Picker(tr("Qué se ve"), selection: $shown) {
            Text(mine.isEmpty ? tr("Tus peticiones") : tr("Tus peticiones (\(mine.count))")).tag(Shown.asked)
            Text(told.isEmpty ? tr("Tus avisos") : tr("Tus avisos (\(told.count))")).tag(Shown.told)
        }.pickerStyle(.segmented)
        if shown == .asked {
            if mine.isEmpty { Blank(icon: "text.badge.plus", title: tr("Pide lo que eches en falta"), text: tr("Escribe arriba un libro o una serie. Quien lleva la biblioteca lo verá, y te avisaremos cuando llegue.")) }
            ForEach(mine) { r in
                AskedCard(request: r) { withdraw(r) } again: { again(r) }
            }
        } else {
            if told.isEmpty { Blank(icon: "checkmark.bubble", title: tr("No has avisado de nada"), text: tr("Si un libro no se abre o no es el que dice, avisa desde su ficha o mientras lo lees.")) }
            ForEach(told) { r in ToldCard(report: r) }
        }
    }

    private func ask(_ r: BookRequest) {
        guard sending.insert(r.title).inserted else { return }
        Haptic.tap(); writing = false
        Task {
            defer { sending.remove(r.title) }
            do {
                if let done = try await model.api?.ask(r) { mine.removeAll { $0.id == done.id }; mine.insert(done, at: 0); Haptic.done(); model.say(tr("Pedido. Te avisaremos cuando llegue")) }
            } catch { model.say(model.message(error)) }
        }
    }
    private func withdraw(_ r: BookRequest) {
        mine.removeAll { $0.id == r.id }
        Task { do { try await model.api?.withdraw(r.id) } catch { model.say(model.message(error)); await load() } }
    }
    /// The old one goes first: with both on their way at once, the server could take the new one for the old, and then drop it.
    private func again(_ r: BookRequest) {
        mine.removeAll { $0.id == r.id }
        Task {
            do { try await model.api?.withdraw(r.id) } catch { model.say(model.message(error)); await load(); return }
            ask(BookRequest(kind: r.kind, title: r.title, authors: r.authors, year: r.year, cover: r.cover, note: r.note))
        }
    }
    private func load() async {
        do { mine = try await model.api?.requests() ?? []; problem = "" } catch let e as APIError where e.status == 404 { unsupported = true } catch { if !Task.isCancelled { problem = model.message(error) } }
        if let r = try? await model.api?.reports() { told = r }
    }
    private func look() async {
        let t = text
        guard t.count >= 2 else { found = []; library = []; looking = false; searched = ""; missed = false; return }
        looking = true
        // Apple allows some twenty questions a minute.
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled else { return }
        var q = Query(); q.text = t
        let asked = q
        async let there = try? Wanted.find(t), here = try? model.api?.books(asked, page: 0)
        let (w, b) = await (there, here)
        guard !Task.isCancelled else { return }
        library = b?.items ?? []; found = w ?? []; missed = w == nil; searched = t; looking = false
    }
}

/// Where something asked for or told of stands: with a drawing and a word, never by its colour alone.
struct StateTag: View {
    let status: BookRequest.Status
    var pending = tr("Pendiente"), done = tr("Ya está"), refused = tr("No se pudo")
    var body: some View {
        let icon = status == .pending ? "clock" : status == .done ? "checkmark" : "xmark"
        Label(status == .pending ? pending : status == .done ? done : refused, systemImage: icon).labelStyle(Snug())
            .font(.footnote.weight(.semibold)).foregroundStyle(status == .done ? Color.onLeaf : Color.ink)
            .padding(.horizontal, 12).frame(minHeight: 30).background(status == .done ? Color.leaf : Color.soft, in: Corners.pill).fixedSize()
    }
    private struct Snug: LabelStyle { func makeBody(configuration: Configuration) -> some View { HStack(spacing: 5) { configuration.icon.imageScale(.small); configuration.title } } }
}
/// What whoever runs the library has said.
private struct Said: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(tr("Te han contestado")).font(.caption.weight(.semibold)).foregroundStyle(Color.quiet)
            Text(text).font(.callout).foregroundStyle(Color.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(Color.soft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
private struct AskedCard: View {
    let request: BookRequest
    let withdraw: () -> Void, again: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                RequestCover(url: request.cover, series: request.kind == .series, width: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(request.kind == .series ? tr("Serie \(request.title)") : request.title).font(.callout.weight(.medium)).foregroundStyle(Color.ink)
                    if let a = request.authors.first { Text(a).font(.footnote).foregroundStyle(Color.quiet) }
                    Text(tr("Pedido \(Format.lately(request.createdAt))")).font(.footnote).foregroundStyle(Color.quiet)
                }
                Spacer(minLength: 0)
                StateTag(status: request.status)
            }
            if let n = request.note, !n.isEmpty { Text(n).font(.footnote).foregroundStyle(Color.quiet) }
            if let r = request.reply, !r.isEmpty { Said(text: r) }
            HStack(spacing: 24) {
                if let id = request.bookId { NavigationLink(value: Book(id: id, title: request.title, authors: request.authors)) { Text(tr("Abrir el libro")) } }
                if request.status == .refused { Button(tr("Pedir otra vez"), action: again) }
                Button(request.status == .pending ? tr("Retirar") : tr("Quitar"), action: withdraw).accessibilityLabel(tr("Quitar la petición de \(request.title)"))
            }.buttonStyle(.quiet).padding(.bottom, -8)
        }.card()
    }
}
private struct ToldCard: View {
    let report: Report
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                if let b = report.book { NavigationLink(value: b) { Cover(book: b, width: 52) }.buttonStyle(Pressed()) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(report.book?.title ?? tr("Un libro que ya no está")).font(.callout.weight(.medium)).foregroundStyle(Color.ink)
                    Label(report.kind.name, systemImage: report.kind.icon).font(.footnote).foregroundStyle(Color.quiet)
                    Text(tr("Avisaste \(Format.lately(report.createdAt))")).font(.footnote).foregroundStyle(Color.quiet)
                }
                Spacer(minLength: 0)
                StateTag(status: report.status, done: tr("Resuelto"), refused: tr("Descartado"))
            }
            if let n = report.note, !n.isEmpty { Text(n).font(.footnote).foregroundStyle(Color.quiet) }
            if let r = report.reply, !r.isEmpty { Said(text: r) }
        }.card()
    }
}
struct RequestCover: View {
    let url: String?
    var series = false
    var width: CGFloat = 44
    var body: some View {
        AsyncImage(url: url.flatMap(URL.init(string:))) { $0.resizable().scaledToFill() } placeholder: { Color.soft.overlay { Image(systemName: series ? "square.stack" : "book.closed").foregroundStyle(Color.quiet) } }
            .frame(width: width, height: width * 1.5).clipShape(RoundedRectangle(cornerRadius: 4)).accessibilityHidden(true)
            .background(alignment: .topTrailing) { if series { RoundedRectangle(cornerRadius: 4).fill(Color.quiet.opacity(0.35)).frame(width: width, height: width * 1.5).offset(x: 5, y: -4) } }
    }
}

/// The request seen whole before it is sent, with room for what matters about it.
struct RequestSheet: View {
    @State var request: BookRequest
    let send: (BookRequest) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var author = ""
    @State private var note = ""
    /// Typed by hand: nobody has said who wrote it.
    private var bare: Bool { request.authors.isEmpty }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    RequestCover(url: request.cover, series: request.kind == .series, width: 120).padding(.top, 8)
                    VStack(spacing: 4) {
                        Text(request.title).font(.title(.title2)).foregroundStyle(Color.ink)
                        if !bare { Text([request.authors.joined(separator: ", "), request.year.map(String.init)].compactMap { $0 }.joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.quiet) }
                        if request.kind == .series { Text(tr("Toda la serie")).font(.subheadline.weight(.medium)).foregroundStyle(Color.leaf) }
                    }.multilineTextAlignment(.center)
                    if bare { field(tr("Autor, si lo sabes"), $author) }
                    field(request.kind == .series ? tr("¿Solo algunos tomos? ¿Algo más?") : tr("¿Alguna edición o idioma en concreto?"), $note)
                }
                .frame(maxWidth: 520).padding(20).frame(maxWidth: .infinity)
            }
            .background(Color.page)
            .safeAreaInset(edge: .bottom) {
                Button {
                    var r = request
                    let a = author.trimmingCharacters(in: .whitespacesAndNewlines), n = note.trimmingCharacters(in: .whitespacesAndNewlines)
                    if bare, !a.isEmpty { r.authors = [String(a.prefix(200))] }
                    if !n.isEmpty { r.note = String(n.prefix(500)) }
                    send(r); dismiss()
                } label: { Text(tr("Enviar la petición")).frame(maxWidth: .infinity) }
                    .buttonStyle(Filled()).frame(maxWidth: 520).padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: .infinity).background(Color.page)
            }
            .navigationTitle(request.kind == .series ? tr("Pedir una serie") : tr("Pedir un libro")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } } }
        }
        .presentationDetents([.large])
    }
    private func field(_ hint: String, _ text: Binding<String>) -> some View {
        TextField(hint, text: text, axis: .vertical).lineLimit(1...4).padding(14).background(Color.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: What is wrong with a book

extension Report.Kind {
    var name: String {
        switch self {
        case .broken: return tr("No funciona bien")
        case .wrong: return tr("No es este libro")
        case .details: return tr("Tiene datos mal")
        case .cover: return tr("La portada")
        case .other: return tr("Otra cosa")
        }
    }
    var about: String {
        switch self {
        case .broken: return tr("No se abre, le falta algo o se ve mal")
        case .wrong: return tr("Dentro hay otro, u otro idioma")
        case .details: return tr("Título, autor, serie o resumen")
        case .cover: return tr("No es la suya o no se ve")
        case .other: return tr("Cuéntalo con tus palabras")
        }
    }
    /// What is most often behind each: a tap in place of a sentence.
    var causes: [String] {
        switch self {
        case .broken: return [tr("No se abre"), tr("Le faltan páginas"), tr("Faltan imágenes"), tr("Letras raras"), tr("Texto descolocado")]
        case .wrong: return [tr("Es otro libro"), tr("Está en otro idioma"), tr("Está repetido")]
        case .details: return [tr("Título"), tr("Autor"), tr("Serie o número"), tr("Resumen"), tr("Año"), tr("Categoría")]
        case .cover: return [tr("Es de otro libro"), tr("Se ve borrosa"), tr("No tiene")]
        case .other: return []
        }
    }
    var hint: String {
        switch self {
        case .broken: return tr("¿Dónde pasa? Capítulo, página…")
        case .wrong: return tr("¿Cuál es en realidad?")
        case .details: return tr("¿Cómo debería ser?")
        case .cover: return tr("Algo más, si quieres")
        case .other: return tr("¿Qué le pasa?")
        }
    }
    var icon: String { switch self { case .broken: return "exclamationmark.triangle"; case .wrong: return "questionmark.folder"; case .details: return "character.cursor.ibeam"; case .cover: return "photo"; case .other: return "ellipsis.bubble" } }
}

/// Telling whoever runs the library that something is wrong with a book.
struct ReportSheet: View {
    let book: Book
    /// Where it is open, when it is told of while reading.
    var place = ""
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var kind: Report.Kind?
    @State private var causes: Set<String> = []
    @State private var note = ""
    @State private var saysPlace = true
    @State private var before: Report?
    @State private var sending = false
    @State private var problem = ""
    private var words: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool { kind != nil && (kind != .other || !words.isEmpty) && !sending }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        BookLine(book: book).card()
                        if let before { already(before) }
                        Heading(title: tr("¿Qué le pasa?"))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) { ForEach(Report.Kind.allCases, id: \.self) { tile($0) } }
                        if let kind { more(kind).id("mas") }
                        if !problem.isEmpty { Wrong(text: problem) }
                    }
                    .frame(maxWidth: 620).padding(20).frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: kind) { _ in
                    // What there is to choose appears with this change: only once it is laid out can it be scrolled to.
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 120_000_000)
                        withAnimation(Appearance.shared.stillness ? nil : .easeOut(duration: 0.25)) { scroll.scrollTo("mas", anchor: .bottom) }
                    }
                }
            }
            .background(Color.page)
            .settles(on: kind).settles(on: problem)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Button { send() } label: { DoingLabel(text: tr("Enviar el aviso"), state: sending ? .going : .nothing, tint: .onMain).frame(maxWidth: .infinity) }.buttonStyle(Filled()).disabled(!ready)
                    Text(tr("Lo verá quien lleva la biblioteca, con tu nombre. Te avisaremos cuando lo resuelva.")).font(.caption).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
                }.frame(maxWidth: 620).padding(.horizontal, 20).padding(.vertical, 12).frame(maxWidth: .infinity).background(Color.page)
            }
            .navigationTitle(tr("Avisar de un problema")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } } }
        }
        .task { before = (try? await model.api?.reports())?.first { $0.book?.id == book.id && $0.status == .pending } }
    }
    private func already(_ r: Report) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Label(tr("Ya avisaste \(Format.lately(r.createdAt))"), systemImage: "clock").font(.subheadline.weight(.semibold)); Spacer(minLength: 0) }
            Text(([r.kind.name, r.note] as [String?]).compactMap { $0 }.joined(separator: ". ")).font(.footnote).foregroundStyle(Color.quiet)
            Text(tr("Está pendiente. Si es por lo mismo, no hace falta repetirlo.")).font(.footnote).foregroundStyle(Color.quiet)
        }.card()
    }
    private func tile(_ k: Report.Kind) -> some View {
        let on = kind == k, shape = RoundedRectangle(cornerRadius: Appearance.shared.corners.block, style: .continuous)
        return Button { if !on { kind = k; causes = [] }; Haptic.tap() } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack { Image(systemName: k.icon).font(.title3).foregroundStyle(on ? Color.onMain : Color.leaf); Spacer(); if on { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Color.onMain) } }.frame(minHeight: 26).accessibilityHidden(true)
                Text(k.name).font(.callout.weight(.semibold)).foregroundStyle(on ? Color.onMain : Color.ink)
                Text(k.about).font(.caption).foregroundStyle(on ? Color.onMain.opacity(0.8) : Color.quiet)
                Spacer(minLength: 0)
            }
            .multilineTextAlignment(.leading).padding(14).frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
            .background(on ? Color.main : Color.surface, in: shape).contentShape(shape)
        }
        .buttonStyle(Pressed()).accessibilityLabel(k.name).accessibilityHint(k.about).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func more(_ k: Report.Kind) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !k.causes.isEmpty {
                Text(tr("Marca lo que sea")).font(.subheadline.weight(.semibold))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(k.causes, id: \.self) { c in
                        let on = causes.contains(c)
                        Button { if on { causes.remove(c) } else { causes.insert(c) }; Haptic.tap() } label: {
                            Label(c, systemImage: on ? "checkmark" : "plus").font(.footnote.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.85)
                                .foregroundStyle(on ? Color.onLeaf : Color.ink).frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 8).background(on ? Color.leaf : Color.soft, in: Corners.pill)
                        }.buttonStyle(Pressed()).accessibilityLabel(c).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            TextField(k.hint, text: $note, axis: .vertical).lineLimit(2...6).padding(12).background(Color.soft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if !place.isEmpty { Toggle(isOn: $saysPlace) { VStack(alignment: .leading, spacing: 2) { Text(tr("Decir por dónde vas")); Text(place).font(.footnote).foregroundStyle(Color.quiet) } } }
        }.card()
    }
    private func send() {
        guard let kind, ready else { return }
        sending = true; problem = ""
        let said = [kind.causes.filter(causes.contains).joined(separator: ", "), words, saysPlace ? place : ""].filter { !$0.isEmpty }.joined(separator: "\n")
        Task {
            defer { sending = false }
            do { try await model.api?.report(book.id, kind, note: said); Haptic.done(); model.say(tr("Enviado. Gracias por avisar")); dismiss() }
            catch { problem = (error as? APIError)?.status == 404 ? tr("Tu servidor aún no lo admite.") : model.message(error) }
        }
    }
}

/// Which book is the one with the problem.
struct ReportPickView: View {
    @EnvironmentObject private var model: AppModel
    @State private var typed = ""
    @State private var books: [Book] = []
    @State private var ready = false
    @State private var problem = ""
    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { await look() } }
            Section(typed.isEmpty ? tr("Lo que estás leyendo") : tr("En la biblioteca")) {
                ForEach(books) { b in Button { model.reporting = b } label: { BookLine(book: b).contentShape(Rectangle()) } }
                if ready, books.isEmpty, problem.isEmpty { Text(typed.isEmpty ? tr("Busca el libro por su título o su autor.") : tr("No hay ninguno")).foregroundStyle(Color.quiet) }
            }
        }
        .searchable(text: $typed, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Título, autor o serie")).autocorrectionDisabled()
        .navigationTitle(tr("¿Qué libro es?")).navigationBarTitleDisplayMode(.inline)
        .task(id: typed) { if ready { try? await Task.sleep(for: .milliseconds(300)) }; if !Task.isCancelled { await look() } }
    }
    private func look() async {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            var found: [Book] = []
            if t.isEmpty { found = try await model.api?.home().continueReading ?? [] } else { var q = Query(); q.text = t; found = try await model.api?.books(q, page: 0).items ?? [] }
            guard !Task.isCancelled else { return }
            books = found; problem = ""
        } catch { if !Task.isCancelled { problem = model.message(error) } }
        ready = true
    }
}

/// For whoever runs the server: each thing asked for, once, with everyone who wants it.
struct AllRequestsView: View {
    private struct Same: Identifiable { var first: BookRequest, all: [BookRequest]; var id: String { first.id } }
    @EnvironmentObject private var model: AppModel
    @State private var all: [BookRequest] = []
    @State private var ready = false
    @State private var problem = ""
    @State private var refusing: [BookRequest] = []
    @State private var asksWhy = false
    @State private var writes = false
    @State private var reply = ""
    @State private var busy = false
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
        .confirmationDialog(tr("¿Por qué no?"), isPresented: $asksWhy, titleVisibility: .visible) {
            ForEach([tr("No lo encuentro"), tr("Todavía no ha salido"), tr("No está en ese idioma")], id: \.self) { w in Button(w) { answer(refusing, .refused, w) } }
            Button(tr("Escribir otra cosa…")) { reply = ""; writes = true }
            Button(tr("Cancelar"), role: .cancel) {}
        }
        .alert(tr("¿Por qué no?"), isPresented: $writes) {
            TextField(tr("Explícalo, si quieres"), text: $reply)
            Button(tr("Contestar")) { answer(refusing, .refused, reply) }
            Button(tr("Cancelar"), role: .cancel) {}
        }
    }
    private func together(_ list: [BookRequest]) -> [Same] {
        list.reduce(into: []) { t, r in if let i = t.firstIndex(where: { $0.first.isSame(as: r) && $0.first.status == r.status }) { t[i].all.append(r) } else { t.append(Same(first: r, all: [r])) } }
    }
    @ViewBuilder private func section(_ name: String, _ list: [BookRequest]) -> some View {
        let groups = together(list)
        if !groups.isEmpty { Section(name) { ForEach(groups) { row($0) } } }
    }
    private func row(_ g: Same) -> some View {
        let r = g.first, who = g.all.compactMap(\.username)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 14) {
                RequestCover(url: r.cover, series: r.kind == .series, width: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(r.kind == .series ? tr("Serie \(r.title)") : r.title).font(.callout.weight(.medium)).foregroundStyle(Color.ink)
                    if !r.authors.isEmpty { Text(r.authors.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet) }
                    Text(who.count > 1 ? tr("Lo piden \(who.count): \(who.joined(separator: ", "))") : tr("Lo pide \(who.first ?? tr("alguien")), \(Format.lately(r.createdAt))")).font(.footnote).foregroundStyle(Color.quiet)
                }
                Spacer(minLength: 0)
                Menu {
                    if r.status != .pending { Button { answer(g.all, .pending, nil) } label: { Label(tr("Dejar pendiente"), systemImage: "clock") } }
                    Button { UIPasteboard.general.string = ([r.title] + r.authors).joined(separator: ", ") } label: { Label(tr("Copiar título y autor"), systemImage: "doc.on.doc") }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Color.quiet).frame(width: 44, height: 44) }.accessibilityLabel(tr("Más opciones"))
            }
            ForEach(g.all.filter { !($0.note ?? "").isEmpty }) { n in Text(n.note ?? "").font(.callout).foregroundStyle(Color.ink) }
            if let t = r.reply, !t.isEmpty { Text(t).font(.footnote).foregroundStyle(Color.quiet) }
            if r.status == .pending {
                HStack(spacing: 10) {
                    Button { answer(g.all, .done, nil) } label: { Label(tr("Ya está"), systemImage: "checkmark").frame(maxWidth: .infinity) }.buttonStyle(Filled())
                    Button { refusing = g.all; asksWhy = true } label: { Text(tr("No se puede")).frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true))
                }.disabled(busy)
            } else { StateTag(status: r.status) }
        }.padding(.vertical, 6)
    }
    private func answer(_ list: [BookRequest], _ s: BookRequest.Status, _ text: String?) {
        busy = true
        Task {
            defer { busy = false }
            do { for r in list { try await model.api?.answer(r.id, s, reply: text.flatMap { $0.isEmpty ? nil : $0 }) }; Haptic.done(); await load() } catch { await load(); problem = model.message(error) }
        }
    }
    private func load() async { do { all = try await model.api?.allRequests() ?? []; ready = true; problem = "" } catch { if !Task.isCancelled { problem = model.message(error) } } }
}
