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

    var body: some View {
        ZStack {
            Color.page.ignoresSafeArea()
            if let model {
                Reading(model: model, close: close)
            } else {
                VStack(spacing: 20) {
                    Cover(book: book, width: 130)
                    if problem.isEmpty {
                        if let f = downloads.busy[book.id], f > 0 { Meter(value: f).frame(width: 130) } else { ProgressView() }
                    } else {
                        Text(problem).multilineTextAlignment(.center)
                        Button("Volver a intentarlo") { problem = ""; Task { await open() } }.buttonStyle(Filled())
                    }
                }.padding(32)
            }
        }
        .overlay(alignment: .topLeading) { if model == nil { Button { dismiss() } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }.accessibilityLabel("Cerrar el libro").padding(.leading, 8) } }
        .task { await open() }
    }

    private func close() { model?.close(); dismiss() }

    private func open() async {
        guard model == nil else { return }
        do {
            async let where_ = app.sync?.open(book.id)
            let file = try await downloads.file(for: book)
            let opening = await where_ ?? Opening()
            let m: ReadingModel = file.pathExtension == "pdf" ? try PdfModel(file: file, book: book, app: app, opening: opening) : try await EpubModel.open(file, book: book, app: app, opening: opening)
            m.offerWayBack(opening.previous)
            model = m
        } catch is CancellationError {
        } catch let e as APIError { problem = e.message
        } catch is URLError { problem = "Sin conexión, y este libro no está descargado."
        } catch { problem = "No se puede abrir este libro. El archivo parece estar dañado." }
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
    @Environment(\.colorScheme) private var scheme
    @State private var sheet: Panel?
    @State private var sliding: Double?
    private enum Panel: String, Identifiable { case contents, search, settings; var id: String { rawValue } }

    var body: some View {
        let paper = model.paper
        ZStack {
            Color(rgb: paper.background).ignoresSafeArea()
            GeometryReader { g in page(g) }
            if model.settings.brightness < 1 { Color.black.opacity(1 - model.settings.brightness).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true) }
        }
        .overlay(alignment: .bottom) { if !model.bars, model.pageIsWhole { Text(model.foot).font(.caption2).monospacedDigit().foregroundStyle(Color(rgb: paper.text).opacity(0.55)).lineLimit(1).padding(.bottom, 4).allowsHitTesting(false) } }
        .overlay(alignment: .top) { if model.bars { top.transition(.move(edge: .top).combined(with: .opacity)) } }
        .overlay(alignment: .bottom) {
            VStack(spacing: 10) {
                if let t = model.toast { pill { Text(t) } }
                if let epub = model as? EpubModel { EpubExtras(model: epub) }
                if let b = model.back { pill { Button(b.label) { model.back = nil; b.go() }; Button { model.back = nil } label: { Image(systemName: "xmark") }.accessibilityLabel("Quedarse aquí") } }
                if model.bars { bottom.transition(.move(edge: .bottom).combined(with: .opacity)) }
            }
            .padding(.bottom, model.bars ? 0 : 26)
        }
        .ignoresSafeArea(.keyboard)
        .animation(.easeOut(duration: 0.2), value: model.bars)
        .statusBarHidden(!model.bars)
        .persistentSystemOverlays(model.bars ? .automatic : .hidden)
        .preferredColorScheme(model.settings.theme == .auto ? nil : paper.isDark ? .dark : .light)
        .sheet(item: $sheet) { p in
            switch p {
            case .contents: ContentsSheet(model: model)
            case .search: SearchSheet(model: model)
            case .settings: SettingsSheet(settings: $model.settings, isPDF: model is PdfModel)
            }
        }
        .onAppear { model.deviceIsDark = scheme == .dark; awake() }
        .onChange(of: scheme) { s in if model.settings.theme == .auto { model.deviceIsDark = s == .dark } }
        .onChange(of: model.settings.awake) { _ in awake() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .accessibilityAction(.escape) { close() }
    }

    /// With the bars up, the page steps back until all of it fits between them: they never hide a line.
    private func page(_ g: GeometryProxy) -> some View {
        let isPDF = model is PdfModel
        let safe = (top: g.safeAreaInsets.top, bottom: g.safeAreaInsets.bottom), height = g.size.height + safe.top + safe.bottom
        // A PDF stays clear of the notch and of the line at the foot by itself.
        let room = isPDF ? (top: CGFloat(0), bottom: CGFloat(0)) : model.margins(safe: safe)
        let frame = isPDF ? (y: CGFloat(0), height: g.size.height - 22) : (y: -safe.top, height: height)
        let text = max(1, frame.height - room.top - room.bottom), free = g.size.height - Self.topBar - bottomBar - 20
        let small = model.bars && model.pageIsWhole && free > 120
        let scale = small ? min(1, free / text) : 1
        return Page(controller: model.view)
            .frame(width: g.size.width, height: frame.height)
            .scaleEffect(scale, anchor: .top)
            .offset(y: small ? Self.topBar + 10 - room.top * scale : frame.y)
    }
    private static let topBar: CGFloat = 48
    private let bottomBar: CGFloat = 80

    private func awake() { UIApplication.shared.isIdleTimerDisabled = model.settings.awake }

    private func pill(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 14) { content() }.font(.subheadline.weight(.medium)).padding(.horizontal, 18).padding(.vertical, 12).background(.regularMaterial, in: Capsule()).shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }

    private var top: some View {
        HStack(spacing: 0) {
            button("chevron.left", "Cerrar el libro", action: close)
            Text(model.book.title).font(.subheadline.weight(.semibold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            button("list.bullet", "Índice") { sheet = .contents }
            if model.canListen, let epub = model as? EpubModel { button("speaker.wave.2", "Leer en voz alta") { epub.listen() } }
            button("magnifyingglass", "Buscar en el libro") { sheet = .search }
            button(model.bookmarkHere == nil ? "bookmark" : "bookmark.fill", model.bookmarkHere == nil ? "Añadir marcador" : "Quitar marcador") { model.toggleBookmark() }
            button("textformat.size", "Ajustes de lectura") { sheet = .settings }
        }
        .padding(.horizontal, 4).background(.bar)
    }
    private func button(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: 18)).frame(width: 42, height: 48) }.accessibilityLabel(label)
    }

    private var bottom: some View {
        VStack(spacing: 4) {
            HStack { Text(model.chapter.isEmpty ? model.foot : model.chapter).lineLimit(1); Spacer(); Text(Format.percent(sliding ?? model.progress)).monospacedDigit() }.font(.footnote).foregroundStyle(Color.quiet)
            Slider(value: Binding(get: { sliding ?? model.progress }, set: { sliding = $0 }), in: 0...1) { editing in
                if !editing, let to = sliding { model.go(toProgress: to); sliding = nil }
            }.tint(Color.leaf).accessibilityLabel("Posición en el libro").accessibilityValue(Format.percent(model.progress))
        }
        .padding(.horizontal, 20).padding(.top, 10).background(.bar)
    }
}

/// What only an epub has: the voice, highlights, footnotes and images.
private struct EpubExtras: View {
    @ObservedObject var model: EpubModel

    var body: some View {
        VStack(spacing: 10) {
            if model.bars, let image = model.offered {
                Button { model.picture = image } label: { Label("Ampliar la imagen", systemImage: "arrow.up.left.and.arrow.down.right") }.buttonStyle(Filled())
            }
            if let voice = model.voice { ListenBar(voice: voice, rate: $model.settings.voiceRate) }
        }
        .sheet(item: $model.touched) { MarkSheet(model: model, mark: $0) }
        .sheet(item: $model.writingNote) { NoteSheet(model: model, mark: $0) }
        .sheet(isPresented: Binding(get: { model.footnote != nil }, set: { if !$0 { model.footnote = nil } })) {
            NavigationStack {
                ScrollView { Text(model.footnote ?? "").font(.system(.body, design: .serif)).lineSpacing(4).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(20) }
                    .navigationTitle("Nota").navigationBarTitleDisplayMode(.inline)
            }.presentationDetents([.fraction(0.3), .medium, .large])
        }
        .fullScreenCover(isPresented: Binding(get: { model.picture != nil }, set: { if !$0 { model.picture = nil } })) { if let p = model.picture { PictureView(image: p) } }
    }
}

private struct ListenBar: View {
    @ObservedObject var voice: Voice
    @Binding var rate: Double
    private static let rates = [0.75, 1, 1.25, 1.5, 1.75, 2]

    var body: some View {
        HStack(spacing: 4) {
            icon("backward.end.fill", "Frase anterior") { voice.previous() }
            icon(voice.playing ? "pause.fill" : "play.fill", voice.playing ? "Pausar" : "Seguir escuchando", size: 22) { voice.toggle() }
            icon("forward.end.fill", "Frase siguiente") { voice.next() }
            Menu { Picker("Velocidad", selection: $rate) { ForEach(Self.rates, id: \.self) { Text(text($0)).tag($0) } } } label: { Text(text(rate)).font(.subheadline.weight(.semibold)).frame(minWidth: 52, minHeight: 44) }.accessibilityLabel("Velocidad \(text(rate))")
            Menu {
                Picker("Temporizador", selection: $voice.sleep) {
                    Text("Sin temporizador").tag(Voice.Sleep.off)
                    ForEach([10, 20, 30, 60], id: \.self) { Text("\($0) minutos").tag(Voice.Sleep.minutes($0)) }
                    Text("Al acabar el capítulo").tag(Voice.Sleep.chapter)
                }
            } label: { Image(systemName: voice.sleep == .off ? "moon" : "moon.fill").frame(width: 44, height: 44) }.accessibilityLabel("Temporizador")
            icon("xmark", "Dejar de escuchar") { voice.stop() }
        }
        .padding(.horizontal, 8).background(.regularMaterial, in: Capsule()).shadow(color: .black.opacity(0.15), radius: 8, y: 3)
    }
    private func text(_ r: Double) -> String { r.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "es"))) + "×" }
    private func icon(_ name: String, _ label: String, size: CGFloat = 16, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: size)).frame(width: 44, height: 50) }.accessibilityLabel(label)
    }
}

private struct MarkSheet: View {
    let model: EpubModel
    @State var mark: Mark
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var card: Image?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(mark.text ?? "").font(.system(.callout, design: .serif)).lineLimit(3)
                if let n = mark.note, !n.isEmpty { Text(n).font(.subheadline).foregroundStyle(Color.quiet) }
                HStack {
                    ForEach(HighlightColor.allCases, id: \.self) { c in
                        Button { mark.color = c; UserDefaults.standard.set(c.rawValue, forKey: "color"); model.put(mark) } label: {
                            Circle().fill(Color(rgb: c.rgb)).frame(width: 36, height: 36).overlay { if mark.color == c { Image(systemName: "checkmark").foregroundStyle(.white).font(.footnote.bold()) } }
                        }.frame(maxWidth: .infinity).accessibilityLabel("Color \(c.rawValue)").accessibilityAddTraits(mark.color == c ? .isSelected : [])
                    }
                }
                if mark.location.hasPrefix("{") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(HighlightStyle.allCases, id: \.self) { s in
                                Button { mark.style = s; UserDefaults.standard.set(s.rawValue, forKey: "estilo"); model.put(mark) } label: {
                                    VStack(spacing: 8) { StyleSample(style: s, color: mark.color ?? .amarillo); Text(s.name).font(.caption2) }
                                        .padding(.horizontal, 10).frame(minWidth: 78, minHeight: 66)
                                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(mark.style == s ? Color.ink : .gray.opacity(0.3), lineWidth: mark.style == s ? 2 : 1))
                                }.buttonStyle(.plain).accessibilityLabel("Estilo \(s.name)").accessibilityAddTraits(mark.style == s ? .isSelected : [])
                            }
                        }.padding(.horizontal, 24)
                    }.padding(.horizontal, -24)
                }
                HStack {
                    action("Nota", "square.and.pencil") { let m = mark; dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { model.writingNote = m } }
                    action("Copiar", "doc.on.doc") { UIPasteboard.general.string = mark.text; dismiss(); model.say("Copiado") }
                    if let card {
                        ShareLink(item: card, preview: SharePreview(model.book.title, image: card)) { label("Imagen", "photo") }.buttonStyle(.plain)
                    }
                    action("Quitar", "trash") { model.remove(mark); dismiss() }
                }
            }
            .padding(24)
        }
        .presentationDetents([.height(350), .large]).presentationDragIndicator(.visible)
        .task { card = QuoteCard.picture(text: mark.text ?? "", book: model.book, dark: scheme == .dark) }
    }
    private func label(_ title: String, _ icon: String) -> some View { VStack(spacing: 6) { Image(systemName: icon).font(.title3); Text(title).font(.caption) }.frame(maxWidth: .infinity, minHeight: 48) }
    private func action(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View { Button(action: run) { label(title, icon) }.buttonStyle(.plain) }
}

private struct NoteSheet: View {
    let model: EpubModel
    @State var mark: Mark
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(mark.text ?? "").font(.system(.callout, design: .serif)).foregroundStyle(Color.quiet).lineLimit(4) }
                Section { TextField("Tu nota", text: $text, axis: .vertical).lineLimit(4...12).focused($focused) }
            }
            .navigationTitle("Nota").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Guardar") { mark.note = String(text.prefix(4000)); model.put(mark); dismiss() } }
            }
        }
        .onAppear { text = mark.note ?? ""; focused = true }
        .presentationDetents([.medium, .large])
    }
}

private struct ContentsSheet: View {
    @ObservedObject var model: ReadingModel
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var typed = ""

    var body: some View {
        NavigationStack {
            Group {
                switch tab {
                case 0: contents
                case 1: list(model.bookmarks, empty: "No has puesto ningún marcador") { m in Text(m.label.isEmpty ? "Marcador" : m.label) }
                default:
                    list(model.highlights, empty: "Mantén el dedo sobre el texto para subrayarlo") { m in
                        HStack(alignment: .top, spacing: 12) {
                            Capsule().fill(Color(rgb: (m.color ?? .amarillo).rgb)).frame(width: 4)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(m.text ?? "").font(.system(.callout, design: .serif)).lineLimit(5)
                                if let n = m.note, !n.isEmpty { Text(n).font(.footnote).foregroundStyle(Color.quiet) }
                                if !m.label.isEmpty { Text(m.label).font(.caption).foregroundStyle(Color.quiet) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Índice").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("", selection: $tab) { Text("Capítulos").tag(0); Text("Marcadores").tag(1); if model is EpubModel { Text("Subrayados").tag(2) } }.pickerStyle(.segmented)
                }
                ToolbarItem(placement: .bottomBar) {
                    if tab == 2, !model.highlights.isEmpty { ShareLink(item: Format.notes(title: model.book.title, authors: model.book.authors, marks: model.highlights)) { Label("Compartir", systemImage: "square.and.arrow.up").labelStyle(.titleAndIcon) } }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var contents: some View {
        ScrollViewReader { proxy in
            List {
                if let pdf = model as? PdfModel {
                    HStack {
                        TextField("Ir a la página (1–\(pdf.pageCount))", text: $typed).keyboardType(.numberPad)
                        Button("Ir") { if let n = Int(typed), n >= 1, n <= pdf.pageCount { dismiss(); model.jump(to: String(n)) } }.disabled(Int(typed) == nil)
                    }
                }
                if model.toc.isEmpty { Text("Este libro no trae índice").foregroundStyle(Color.quiet) }
                ForEach(model.toc) { e in
                    Button { dismiss(); e.go() } label: {
                        HStack { Text(e.title).fontWeight(e.isCurrent() ? .semibold : .regular).padding(.leading, CGFloat(e.depth) * 16); Spacer(); if e.isCurrent() { Image(systemName: "book.fill").font(.caption).foregroundStyle(Color.leaf) } }
                    }.id(e.id)
                }
            }
            .listStyle(.plain)
            .onAppear { if let now = model.toc.first(where: { $0.isCurrent() }) { proxy.scrollTo(now.id, anchor: .center) } }
        }
    }

    private func list(_ marks: [Mark], empty: String, @ViewBuilder _ row: @escaping (Mark) -> some View) -> some View {
        List {
            ForEach(marks) { m in Button { dismiss(); model.jump(to: m.location, text: m.text) } label: { row(m) }.buttonStyle(.plain) }
                .onDelete { for m in $0.map({ marks[$0] }) { model.remove(m) } }
        }
        .listStyle(.plain)
        .overlay { if marks.isEmpty { Text(empty).foregroundStyle(Color.quiet).multilineTextAlignment(.center).padding(32) } }
    }
}

private struct SearchSheet: View {
    @ObservedObject var model: ReadingModel
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.hits) { h in
                    Button { dismiss(); h.go() } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            (Text("…\(h.before)") + Text(h.match).bold().foregroundColor(.leaf) + Text("\(h.after)…")).font(.system(.callout, design: .serif)).lineLimit(3)
                            if !h.place.isEmpty { Text(h.place).font(.caption).foregroundStyle(Color.quiet) }
                        }
                    }.buttonStyle(.plain)
                }
                if model.searching { ProgressView().frame(maxWidth: .infinity) }
            }
            .listStyle(.plain)
            .overlay { if !model.searched.isEmpty, !model.searching, model.hits.isEmpty { Text("Nada con «\(model.searched)»" + (model is PdfModel ? ". Si las páginas son fotos escaneadas, no se puede buscar en ellas." : "")).foregroundStyle(Color.quiet).multilineTextAlignment(.center).padding(32) } }
            .searchable(text: $typed, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar en el libro")
            .onSubmit(of: .search) { model.find(typed) }
            .autocorrectionDisabled()
            .navigationTitle("Buscar").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { dismiss() } }
        }
        .onAppear { typed = model.searched }
        .presentationDetents([.large])
    }
}

private struct PictureView: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Zoom(image: image).ignoresSafeArea().background(Color.black.ignoresSafeArea())
            .overlay(alignment: .topTrailing) { Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44).background(.regularMaterial, in: Circle()) }.padding().accessibilityLabel("Cerrar la imagen") }
    }

    private struct Zoom: UIViewRepresentable {
        let image: UIImage
        final class Scroll: UIScrollView, UIScrollViewDelegate {
            let picture = UIImageView()
            func viewForZooming(in s: UIScrollView) -> UIView? { picture }
            override func layoutSubviews() { super.layoutSubviews(); if zoomScale == 1 { picture.frame = bounds; contentSize = bounds.size } }
            @objc func twice(_ g: UITapGestureRecognizer) {
                if zoomScale > 1 { setZoomScale(1, animated: true) } else { let p = g.location(in: picture); zoom(to: CGRect(x: p.x - bounds.width / 6, y: p.y - bounds.height / 6, width: bounds.width / 3, height: bounds.height / 3), animated: true) }
            }
        }
        func makeUIView(context: Context) -> Scroll {
            let s = Scroll()
            s.delegate = s; s.maximumZoomScale = 6; s.showsHorizontalScrollIndicator = false; s.showsVerticalScrollIndicator = false
            s.picture.image = image; s.picture.contentMode = .scaleAspectFit; s.picture.isUserInteractionEnabled = true
            s.addSubview(s.picture)
            let tap = UITapGestureRecognizer(target: s, action: #selector(Scroll.twice)); tap.numberOfTapsRequired = 2
            s.addGestureRecognizer(tap)
            return s
        }
        func updateUIView(_ s: Scroll, context: Context) {}
    }
}
