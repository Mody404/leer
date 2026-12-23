import LeerCore
import SwiftUI
import UIKit

/// Gets a book ready and opens it.
struct ReaderView: View {
    let book: Book
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var downloads: Downloads
    @Environment(\.dismiss) private var dismiss
    @State private var model: ReadingModel?
    @State private var problem = ""
    @State private var locked = false
    /// The copy among the downloads is the broken one: opening it again would not help.
    @State private var damaged = false
    @State private var password = ""
    /// Where to open it, when it is not where it was left.
    @State private var place: String?

    var body: some View {
        ZStack {
            Color.page.ignoresSafeArea()
            if let model {
                Reading(model: model, close: close, open: open(next:)).id(book.id)
            } else {
                waiting
            }
        }
        .tint(Color.primary)
        .overlay(alignment: .topLeading) { if model == nil { Button { dismiss() } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel(tr("Cerrar el libro")).padding(.leading, 8) } }
        .task(id: book.id) { await open() }
    }

    private var waiting: some View {
        VStack(spacing: 20) {
            Cover(book: book, width: 130)
            if locked {
                Text(problem.isEmpty ? tr("Este PDF tiene contraseña") : problem).multilineTextAlignment(.center)
                SecureField(tr("Contraseña del PDF"), text: $password).textFieldStyle(.roundedBorder).frame(maxWidth: 280).onSubmit { Task { await open() } }
                Button(tr("Abrir")) { Task { await open() } }.buttonStyle(Filled()).disabled(password.isEmpty)
            } else if problem.isEmpty {
                if let f = downloads.busy[book.id], f > 0 { Meter(value: f).frame(width: 130) } else { ProgressView() }
            } else {
                Text(problem).multilineTextAlignment(.center)
                Button(damaged ? tr("Descargarlo otra vez") : tr("Volver a intentarlo")) { problem = ""; Task { await again() } }.buttonStyle(Filled())
            }
        }
        .padding(32)
    }

    private func close() { model?.close(); dismiss() }
    private func open(next: Book) {
        model?.close()
        model = nil
        problem = ""; locked = false; damaged = false; password = ""; place = nil
        app.read(next)
    }

    /// The broken download stays until there is a good one in its place.
    private func again() async {
        if damaged {
            do { try await downloads.keep(book, again: true) } catch is CancellationError { return } catch { problem = Self.explain(error); return }
            damaged = false
        }
        await open()
    }
    /// What went wrong while bringing the file.
    private static func explain(_ error: Error) -> String {
        if let e = error as? APIError { return e.message }
        let full = tr("No queda espacio en el dispositivo. Libera un poco y prueba otra vez.")
        if let e = error as? CocoaError, e.code == .fileWriteOutOfSpace { return full }
        guard let e = error as? URLError else { return tr("No se ha podido descargar el libro. Prueba otra vez.") }
        switch e.code {
        case .cannotWriteToFile, .cannotCreateFile: return full
        case .timedOut: return tr("El servidor tarda demasiado en responder. Prueba otra vez.")
        default: return tr("Sin conexión, y este libro no está descargado.")
        }
    }

    private func open() async {
        guard model == nil else { return }
        let book = self.book
        if let at = app.openAt { place = at; app.openAt = nil }
        do {
            async let where_ = app.sync?.open(book.id)
            let file = try await downloads.file(for: book)
            let opening = await where_ ?? Opening()
            // Closed, or changed for another, while it was on its way.
            try Task.checkCancellation()
            guard model == nil else { return }
            let m: ReadingModel
            if file.pathExtension == "pdf" { m = try PdfModel(file: file, password: password.isEmpty ? nil : password, book: book, app: app, opening: opening, at: place) } else { m = try await EpubModel.open(file, book: book, app: app, opening: opening, at: place) }
            m.offerWayBack(opening.previous)
            if place != nil { m.offerWayBack(toReading: opening.position) } else if Comeback.isDue(opening.position) { m.offerRecap() }
            locked = false
            model = m
        } catch is CancellationError {
        } catch OpenError.locked { locked = true
        } catch OpenError.wrongPassword { locked = true; problem = tr("Esa no es la contraseña. Prueba otra vez.")
        } catch OpenError.protected { problem = tr("Este libro está protegido por la tienda donde se compró (DRM) y solo se abre con su propia aplicación.")
        } catch let e as APIError { problem = e.message
        } catch let e as URLError { problem = Self.explain(e)
        } catch let e as CocoaError where e.code == .fileWriteOutOfSpace { problem = Self.explain(e)
        } catch {
            if downloads.has(book.id) { damaged = true; problem = tr("La descarga está dañada."); return }
            problem = tr("No se puede abrir este libro. El archivo parece estar dañado.")
            // Only the passing copy: trying again brings it afresh.
            downloads.forget(book.id)
        }
    }
}

private struct Page: UIViewControllerRepresentable {
    let controller: UIViewController
    func makeUIViewController(context: Context) -> UIViewController { controller }
    func updateUIViewController(_ c: UIViewController, context: Context) {}
}

private struct Reading: View {
    @ObservedObject var model: ReadingModel
    let close: () -> Void
    let open: (Book) -> Void
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityVoiceOverEnabled) private var speaks
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var sliding: Double?

    var body: some View {
        dressed
            .statusBarHidden(!model.bars)
            .persistentSystemOverlays(model.bars ? .automatic : .hidden)
            .preferredColorScheme(model.settings.theme == .auto ? nil : model.paper.isDark ? .dark : .light)
            .sheet(item: $model.panel) { p in content(of: p).tint(Color.primary).toggleStyle(.soft) }
            .modifier(PlaceAlert(model: model))
            .background { if model.panel == nil, !model.asksPlace, !model.ending, !writing { Keys(model: model) } }
            .onAppear { model.deviceIsDark = scheme == .dark; awake(); ScreenLock.hold(model.settings.way) }
            .onChange(of: scheme) { s in if model.settings.theme == .auto { model.deviceIsDark = s == .dark } }
            .onChange(of: model.settings.awake) { _ in awake() }
            .onChange(of: model.settings.way) { w in ScreenLock.hold(w) }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; ScreenLock.hold(.free) }
            .accessibilityAction(.escape) { close() }
    }

    private var dressed: some View {
        page
            .overlay(alignment: .bottom) { footer }
            // What floats has a movement of its own; the page keeps the one it had.
            .overlay(alignment: .top) { ZStack(alignment: .top) { upper }.frame(maxWidth: .infinity).animation(moves, value: model.bars).animation(moves, value: model.fresh?.id) }
            .overlay(alignment: .bottom) { lower.animation(moves, value: model.bars).animation(moves, value: floating) }
            .overlay { if model.ending { Ending(model: model, close: close, open: open).transition(.opacity) } }
            .ignoresSafeArea(.keyboard)
            .animation(.easeOut(duration: 0.2), value: model.bars)
            .animation(.easeOut(duration: 0.35), value: model.ending)
    }

    private var moves: Animation { still ? .easeOut(duration: 0.2) : Motion.place }
    /// What there is over the foot of the page, to move when it changes.
    private var floating: [String] {
        [model.toast == nil ? "" : "aviso", model.removed?.id ?? "", model.fresh?.id ?? "", offersRecap ? "repaso" : "", model.elsewhere == nil ? "" : "otro", model.offersBack ? "volver" : ""]
    }
    /// One offer at a time: those about where to go come first.
    private var offersRecap: Bool { model.offersRecap && !model.offersBack && model.elsewhere == nil && !writing }
    private var fromTop: AnyTransition { still ? .opacity : .move(edge: .top).combined(with: .opacity) }
    private var fromFoot: AnyTransition { still ? .opacity : .move(edge: .bottom).combined(with: .opacity) }
    private var growing: AnyTransition { still ? .opacity : .scale(scale: 0.92).combined(with: .opacity) }

    @ViewBuilder private func content(of p: Panel) -> some View {
        switch p {
        case .contents: ContentsSheet(model: model)
        case .search: SearchSheet(model: model)
        case .settings: SettingsSheet(settings: $model.settings, isPDF: model is PdfModel, own: Binding<Bool>(get: { model.ownSettings }, set: { model.keepSettings(here: $0) }))
        case .who: WhoSheet(model: model)
        case .recap(let t): RecapSheet(text: t)
        case .mark(let m): MarkSheet(model: model, mark: m)
        case .note(let m): NoteSheet(model: model, mark: m)
        case .footnote(let t): FootnoteSheet(text: t)
        }
    }

    private var page: some View {
        ZStack {
            Color(rgb: model.around).ignoresSafeArea()
            GeometryReader { g in placed(g) }
            if model.settings.ruler, !model.bars, !writing { Ruler(height: CGFloat(model.settings.rulerHeight), paper: model.paper, place: model.progress) }
            if model.settings.brightness < 1 { Color.black.opacity(1 - model.settings.brightness).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true) }
        }
    }

    /// With the bars up, or the voice's, the page steps back until all of it fits between them: they never hide a line.
    private func placed(_ g: GeometryProxy) -> some View {
        let isPDF = model is PdfModel
        let safe = (top: g.safeAreaInsets.top, bottom: g.safeAreaInsets.bottom), height = g.size.height + safe.top + safe.bottom
        // A PDF stays clear of the notch and of the line at the foot by itself.
        let room = isPDF ? (top: CGFloat(0), bottom: CGFloat(0)) : model.margins(safe: safe)
        let frame = isPDF ? (y: CGFloat(0), height: g.size.height - 22) : (y: -safe.top, height: height)
        let text = max(1, frame.height - room.top - room.bottom), voice = (model as? EpubModel)?.voice != nil, up = model.bars || writing
        let free = up ? g.size.height - Self.topBar - Self.bottomBar - 20 - (voice ? Self.voiceBar : 0) : height - room.top - safe.bottom - 26 - Self.voiceBar
        let small = (up || voice) && model.pageIsWhole && free > 120
        let scale = small ? min(1, free / text) : 1
        return Page(controller: model.view)
            .frame(width: g.size.width, height: frame.height)
            .scaleEffect(scale, anchor: .top)
            .offset(y: !small ? frame.y : up ? Self.topBar + 10 - room.top * scale : frame.y + room.top * (1 - scale))
    }
    private static let topBar: CGFloat = 48
    private static let voiceBar: CGFloat = 62
    private static let bottomBar: CGFloat = 104

    private var writing: Bool { (model as? PdfModel)?.writing ?? false }
    private func awake() { UIApplication.shared.isIdleTimerDisabled = model.settings.awake }

    @ViewBuilder private var footer: some View {
        if writing { EmptyView() } else if !model.bars, speaks {
            // The page itself takes no touches from VoiceOver, so the controls are reached from here.
            Text(model.foot.isEmpty ? Format.percent(model.progress) : model.foot).font(.caption2).monospacedDigit().foregroundStyle(Color(rgb: model.paper.text).opacity(0.55)).lineLimit(1).dynamicTypeSize(...DynamicTypeSize.xxxLarge).padding(.bottom, 4)
                .accessibilityAddTraits(.isButton).accessibilityHint(tr("Muestra los controles"))
                .accessibilityAction { model.bars = true }
                .accessibilityAction(named: Text(tr("Página siguiente"))) { model.turn(onward: true) }
                .accessibilityAction(named: Text(tr("Página anterior"))) { model.turn(onward: false) }
        } else if !model.bars, model.pageIsWhole {
            Text(model.foot).font(.caption2).monospacedDigit().foregroundStyle(Color(rgb: model.paper.text).opacity(0.55)).lineLimit(1).dynamicTypeSize(...DynamicTypeSize.xxxLarge).padding(.bottom, 4).allowsHitTesting(false)
        }
    }

    @ViewBuilder private var upper: some View {
        if writing, let pdf = model as? PdfModel { WritingBar(model: pdf) } else if model.bars { top.transition(fromTop) } else if model.freshOnTop { quick.padding(.top, 8) }
    }
    @ViewBuilder private var quick: some View {
        if let m = model.fresh { QuickBar(model: model, mark: m).transition(growing) }
    }

    private var lower: some View {
        VStack(spacing: 10) {
            if let t = model.toast { HStack { Text(t) }.pilled().transition(growing) }
            if let m = model.removed, model.panel == nil { UndoPill(model: model, mark: m).transition(growing) }
            if let epub = model as? EpubModel { EpubExtras(model: epub, scroller: epub.scroller) }
            if !model.freshOnTop { quick }
            if offersRecap { offer(tr("¿Por dónde ibas?"), no: tr("Ahora no"), go: model.review, drop: model.dropRecap) }
            if let p = model.elsewhere { offer(tr("Has seguido en otro dispositivo. Ir al \(Format.percent(p.progress))"), no: tr("Quedarse aquí"), go: model.goElsewhere) { model.elsewhere = nil } }
            if model.offersBack, let stop = model.trail.stops.last { offer(stop.label, no: tr("Quedarse aquí"), go: { model.goBack() }) { model.offersBack = false } }
            if model.bars { bottom.transition(fromFoot) }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, model.bars ? 0 : 26)
    }
    /// A place to go to, and the way to say no.
    private func offer(_ text: String, no: String, go: @escaping () -> Void, drop: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Button(action: go) { Text(text).multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle()) }
            Button(action: drop) { Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle()) }.accessibilityLabel(no)
        }
        .buttonStyle(Springy()).padding(.trailing, -14).pilled().transition(growing)
    }

    private var top: some View {
        let marked: Bool = model.bookmarkHere != nil
        return HStack(spacing: 0) {
            button("chevron.left", tr("Cerrar el libro"), action: close)
            TitleMenu(model: model)
            button("list.bullet", tr("Índice")) { model.panel = .contents }
            if let pdf = model as? PdfModel { button("pencil.tip", tr("Escribir en la página")) { pdf.write() } }
            if model.canListen, let epub = model as? EpubModel { button("speaker.wave.2", tr("Leer en voz alta")) { epub.listen() } }
            button("magnifyingglass", tr("Buscar en el libro")) { model.panel = .search }
            button(marked ? "bookmark.fill" : "bookmark", marked ? tr("Quitar marcador") : tr("Añadir marcador")) { model.toggleBookmark() }
                .hop(on: model.bookmarks.count)
            button("textformat.size", tr("Ajustes de lectura")) { model.panel = .settings }
        }
        .buttonStyle(Springy()).padding(.horizontal, 4).background(.bar).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
    private func button(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 18)).morphs().frame(width: 42, height: 48).contentShape(Rectangle()) }
            .animation(still ? nil : Motion.touch, value: icon).accessibilityLabel(label)
    }

    /// The room for it is fixed, so its letters only grow so far: any larger and it would hide lines of the page.
    private var bottom: some View {
        VStack(spacing: 2) {
            place
            HStack(spacing: 6) {
                neighbour("backward.end", tr("Capítulo anterior"), model.chapterBehind)
                slider
                neighbour("forward.end", tr("Capítulo siguiente"), model.chapterAhead)
            }
            if !model.remaining.isEmpty { Text(model.remaining).font(.caption2).monospacedDigit().foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4).frame(maxWidth: .infinity).background(.bar).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
    /// Where the page is or, with a finger on the slider, where it would go.
    private var place: some View {
        let to: Double = sliding ?? model.progress
        let title: String = sliding.map { model.chapterTitle(at: $0) } ?? model.chapter
        return HStack {
            Text(title.isEmpty ? model.pageLabel(at: to) : title).lineLimit(1).fontWeight(sliding == nil ? .regular : .semibold)
            Spacer()
            if sliding != nil, !title.isEmpty { Text(model.pageLabel(at: to)).lineLimit(1) }
            Text(Format.percent(to)).monospacedDigit().contentTransition(.numericText()).animation(still || sliding != nil ? nil : Motion.place, value: Format.percent(to))
        }
        .font(.footnote).foregroundStyle(sliding == nil ? Color.secondary : Color.primary).padding(.horizontal, 6)
    }
    private var slider: some View {
        let value: Binding<Double> = Binding<Double>(get: { sliding ?? model.progress }, set: { sliding = $0 })
        return Slider(value: value, in: 0...1) { editing in
            if !editing, let to = sliding { model.slide(to: to); sliding = nil }
        }
        .tint(Color.leafOnBar)
        .overlay(alignment: .bottom) { ChapterTicks(chapters: model.chapters) }
        .accessibilityLabel(tr("Posición en el libro")).accessibilityValue("\(Format.percent(model.progress)), \(model.chapter)")
    }
    @ViewBuilder private func neighbour(_ icon: String, _ label: String, _ c: ChapterList.Item?) -> some View {
        if model.chapters.items.count > 1 {
            Button { if let c { model.go(toNeighbour: c) } } label: { Image(systemName: icon).font(.system(size: 15)).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .buttonStyle(Springy()).disabled(c == nil).accessibilityLabel(label)
        }
    }
}

/// A mark under the slider for each chapter.
private struct ChapterTicks: View {
    let chapters: ChapterList
    var body: some View {
        Canvas { g, size in
            // So many would be a line, not marks.
            guard chapters.items.count > 1, CGFloat(chapters.items.count) * 3.5 < size.width else { return }
            let edge: CGFloat = 13 // half of the knob: the slider does not reach the sides
            for c in chapters.items {
                let x: CGFloat = edge + CGFloat(c.start) * (size.width - 2 * edge)
                g.fill(Path(CGRect(x: x - 0.5, y: 0, width: 1, height: size.height)), with: .color(Color.secondary.opacity(0.6)))
            }
        }
        .frame(height: 5).allowsHitTesting(false).accessibilityHidden(true)
    }
}
