import LeerCore
import SwiftUI
import UIKit

struct MarkSheet: View {
    let model: ReadingModel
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
                        }.frame(maxWidth: .infinity).accessibilityLabel(tr("Color \(c.rawValue)")).accessibilityAddTraits(mark.color == c ? .isSelected : [])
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
                                }.buttonStyle(.plain).accessibilityLabel(tr("Estilo \(s.name)")).accessibilityAddTraits(mark.style == s ? .isSelected : [])
                            }
                        }.padding(.horizontal, 24)
                    }.padding(.horizontal, -24)
                }
                HStack {
                    action(tr("Nota"), "square.and.pencil") { model.panel = .note(mark) }
                    Menu {
                        Button(tr("Solo el texto")) { copy(mark.text ?? "") }
                        Button(tr("Con el libro y el autor")) { copy(Passage.quote(mark.text ?? "", title: model.book.title, authors: model.book.authors)) }
                    } label: { label(tr("Copiar"), "doc.on.doc") }.buttonStyle(.plain).accessibilityLabel(tr("Copiar"))
                    if let card {
                        ShareLink(item: card, preview: SharePreview(model.book.title, image: card)) { label(tr("Imagen"), "photo") }.buttonStyle(.plain)
                    }
                    action(tr("Quitar"), "trash") { model.remove(mark); dismiss() }
                }
            }
            .padding(24)
        }
        .presentationDetents([.height(350), .large]).presentationDragIndicator(.visible)
        .task { card = QuoteCard.picture(text: mark.text ?? "", book: model.book, dark: scheme == .dark) }
    }
    private func copy(_ text: String) { UIPasteboard.general.string = text; dismiss(); model.say(tr("Copiado")) }
    private func label(_ title: String, _ icon: String) -> some View { VStack(spacing: 6) { Image(systemName: icon).font(.title3); Text(title).font(.caption) }.frame(maxWidth: .infinity, minHeight: 48) }
    private func action(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View { Button(action: run) { label(title, icon) }.buttonStyle(.plain) }
}

struct NoteSheet: View {
    let model: ReadingModel
    @State var mark: Mark
    @State private var text = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section { Text(mark.text ?? "").font(.system(.callout, design: .serif)).foregroundStyle(Color.quiet).lineLimit(4) }
                Section { TextField(tr("Tu nota"), text: $text, axis: .vertical).lineLimit(4...12).focused($focused) }
            }
            .navigationTitle(tr("Nota")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Guardar")) { mark.note = String(text.prefix(4000)); model.put(mark); dismiss() } }
            }
        }
        .onAppear { text = mark.note ?? ""; focused = true }
        // Pulling the sheet down must not throw away what was written.
        .interactiveDismissDisabled(text != (mark.note ?? ""))
        .presentationDetents([.medium, .large])
    }
}

struct FootnoteSheet: View {
    let text: String
    var body: some View {
        NavigationStack {
            ScrollView { Text(text).font(.system(.body, design: .serif)).lineSpacing(4).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(20) }
                .navigationTitle(tr("Nota")).navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.fraction(0.3), .medium, .large])
    }
}

private struct ContentsRow: View {
    let entry: TocEntry, current: Bool
    var body: some View {
        HStack {
            Text(entry.title).fontWeight(current ? .semibold : .regular).padding(.leading, CGFloat(entry.depth) * 16)
            Spacer()
            if current { Image(systemName: "book.fill").font(.caption).foregroundStyle(Color.leaf).accessibilityLabel(tr("Estás aquí")) }
        }
    }
}

struct ContentsSheet: View {
    @ObservedObject var model: ReadingModel
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var typed = ""
    @State private var furthest: Position?
    @State private var naming: Mark?
    @State private var name = ""

    var body: some View {
        NavigationStack {
            Group {
                switch tab {
                case 0: contents
                case 3: if let pdf = model as? PdfModel { Thumbnails(model: pdf) { dismiss() } }
                case 1:
                    list(Passage.inOrder(model.bookmarks), empty: tr("No has puesto ningún marcador"), named: true) { m in
                        let at: String = model.whereabouts(m)
                        HStack {
                            Text(m.label.isEmpty ? tr("Marcador") : m.label)
                            Spacer()
                            if at != m.label { Text(at).font(.footnote).monospacedDigit().foregroundStyle(Color.quiet) }
                        }
                        .contentShape(Rectangle())
                    }
                default:
                    list(Passage.inOrder(model.highlights), empty: tr("Mantén el dedo sobre el texto para subrayarlo") + (model is PdfModel ? tr(". En las páginas que son fotos escaneadas no se puede.") : "")) { m in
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
            .navigationTitle(tr("Índice")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .bottomBar) {
                    if tab == 2, !model.highlights.isEmpty { ShareLink(item: Format.notes(title: model.book.title, authors: model.book.authors, marks: Passage.inOrder(model.highlights))) { Label(tr("Compartir"), systemImage: "square.and.arrow.up").labelStyle(.titleAndIcon) } }
                }
                ToolbarItem(placement: .navigationBarTrailing) { if !model.trail.stops.isEmpty { jumps } }
            }
            // Four do not fit beside the title.
            .safeAreaInset(edge: .top, spacing: 0) {
                Picker(tr("Qué ver"), selection: $tab) { Text(tr("Capítulos")).tag(0); Text(tr("Marcadores")).tag(1); Text(tr("Subrayados")).tag(2); if model is PdfModel { Text(tr("Páginas")).tag(3) } }
                    .pickerStyle(.segmented).padding(.horizontal, 16).padding(.vertical, 8).background(.bar)
            }
            .alert(tr("Nombre del marcador"), isPresented: Binding<Bool>(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
                TextField(tr("Nombre"), text: $name)
                Button(tr("Cancelar"), role: .cancel) {}
                Button(tr("Guardar")) { [naming] in if let m = naming { model.name(m, name) } }
            }
        }
        .task { furthest = await model.furthestAhead() }
        .presentationDetents([.medium, .large])
    }

    /// The way back from every jump, the latest first.
    private var jumps: some View {
        Menu {
            Section(tr("Volver a donde estabas")) {
                ForEach(model.trail.stops.reversed()) { s in Button(s.label) { dismiss(); model.bars = false; model.goBack(to: s.id) } }
            }
        } label: { Image(systemName: "clock.arrow.circlepath") }
        .accessibilityLabel(tr("Sitios anteriores"))
    }

    private var contents: some View {
        ScrollViewReader { proxy in
            List {
                if let pdf = model as? PdfModel {
                    HStack {
                        TextField(tr("Ir a la página (1–\(pdf.pageCount))"), text: $typed).keyboardType(.numberPad)
                        Button(tr("Ir")) { if let n = Int(typed), n >= 1, n <= pdf.pageCount { dismiss(); model.jump(to: String(n)) } }.disabled(Int(typed) == nil)
                    }
                }
                if let f = furthest {
                    Button { dismiss(); model.jump(toRead: f) } label: {
                        HStack {
                            Label(tr("Ir a lo más lejos que has leído"), systemImage: "arrow.right.to.line")
                            Spacer()
                            Text(Format.percent(f.progress)).monospacedDigit().foregroundStyle(Color.quiet)
                        }
                    }
                }
                if model.toc.isEmpty { Text(model.tocReady ? tr("Este libro no trae índice") : tr("Cargando…")).foregroundStyle(Color.quiet) }
                ForEach(model.toc) { e in
                    Button { dismiss(); e.go() } label: { ContentsRow(entry: e, current: model.isCurrent(e)) }.id(e.id)
                }
            }
            .listStyle(.plain)
            .onAppear { if let now = model.toc.first(where: { model.isCurrent($0) }) { proxy.scrollTo(now.id, anchor: .center) } }
        }
    }

    private func list(_ marks: [Mark], empty: String, named: Bool = false, @ViewBuilder _ row: @escaping (Mark) -> some View) -> some View {
        List {
            ForEach(marks) { m in Button { dismiss(); model.jump(to: m.location, text: m.text) } label: { row(m) }.buttonStyle(.plain)
                .swipeActions(edge: .leading) { if named { Button(tr("Nombre")) { name = m.label; naming = m }.tint(Color.leaf) } }
                .contextMenu { if named { Button { name = m.label; naming = m } label: { Label(tr("Cambiar el nombre"), systemImage: "pencil") } } }
            }
                .onDelete { for m in $0.map({ marks[$0] }) { model.remove(m) } }
        }
        .listStyle(.plain)
        .overlay { if marks.isEmpty { Text(empty).foregroundStyle(Color.quiet).multilineTextAlignment(.center).padding(32) } }
    }
}

/// Every page of a PDF in small, to find one by its looks.
private struct Thumbnails: View {
    @ObservedObject var model: PdfModel
    let done: () -> Void
    private let columns = [GridItem(.adaptive(minimum: 92, maximum: 150), spacing: 14)]

    var body: some View {
        let here: Int = model.page
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(1...max(1, model.pageCount), id: \.self) { n in
                        Button { done(); if n != here { model.jump(to: String(n)) } } label: { Thumbnail(desk: model.desk, number: n, current: n == here) }
                            .buttonStyle(.plain).id(n)
                    }
                }
                .padding(16)
            }
            .onAppear { proxy.scrollTo(here, anchor: .center) }
        }
    }
}

private struct Thumbnail: View {
    let desk: PdfDesk, number: Int, current: Bool
    @State private var image: UIImage?
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if let image { Image(uiImage: image).resizable().scaledToFit() } else { Color.soft.aspectRatio(0.72, contentMode: .fit) }
            }
            .frame(height: 140)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(current ? Color.leaf : Color.gray.opacity(0.3), lineWidth: current ? 3 : 1))
            Text(String(number)).font(.caption2).monospacedDigit().foregroundStyle(current ? Color.ink : Color.quiet)
        }
        .task(id: number) { if image == nil { image = await desk.picture(number - 1, size: CGSize(width: 280, height: 380)) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Página \(number)")).accessibilityAddTraits(current ? [.isButton, .isSelected] : .isButton)
    }
}

/// Where a name has come up so far: who someone was, without a word of what is still to come.
struct WhoSheet: View {
    @ObservedObject var model: ReadingModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !model.mentions.isEmpty {
                    Text(tr("Desde el principio hasta esta página. Lo que viene después no se mira.")).font(.footnote).foregroundStyle(Color.quiet).listRowSeparator(.hidden)
                }
                ForEach(model.mentions) { h in
                    Button { dismiss(); h.go() } label: { HitRow(hit: h) }.buttonStyle(.plain)
                }
                if model.asking { ProgressView().frame(maxWidth: .infinity) } else if model.mentions.count >= 200 {
                    Text(tr("Solo se muestran las 200 primeras veces.")).font(.footnote).foregroundStyle(Color.quiet)
                }
            }
            .listStyle(.plain)
            .overlay { if !model.asking, model.mentions.isEmpty { Text(tr("«\(model.askedName)» no ha salido hasta esta página")).foregroundStyle(Color.quiet).multilineTextAlignment(.center).padding(32) } }
            .navigationTitle(model.askedName).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Listo")) { dismiss() } }
        }
        .onDisappear { model.stopAsking() }
        .presentationDetents([.medium, .large])
    }
}

private struct HitRow: View {
    let hit: Hit
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            (Text("…\(hit.before)") + Text(hit.match).bold().foregroundColor(.leaf) + Text("\(hit.after)…")).font(.system(.callout, design: .serif)).lineLimit(3)
            if !hit.place.isEmpty { Text(hit.place).font(.caption).foregroundStyle(Color.quiet) }
        }
    }
}

struct SearchSheet: View {
    @ObservedObject var model: ReadingModel
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @FocusState private var writing: Bool

    var body: some View {
        NavigationStack {
            List {
                ForEach(model.hits) { h in
                    Button { dismiss(); h.go() } label: { HitRow(hit: h) }.buttonStyle(.plain)
                }
                if model.searching { ProgressView().frame(maxWidth: .infinity) }
            }
            .listStyle(.plain)
            .overlay { if !model.searched.isEmpty, !model.searching, model.hits.isEmpty { Text(tr("Nada con «\(model.searched)»") + (model is PdfModel ? tr(". Si las páginas son fotos escaneadas, no se puede buscar en ellas.") : "")).foregroundStyle(Color.quiet).multilineTextAlignment(.center).padding(32) } }
            // Not the system's: while it is in use it takes away the button that closes this.
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet).accessibilityHidden(true)
                    TextField(tr("Buscar en el libro"), text: $typed).focused($writing).submitLabel(.search).autocorrectionDisabled().onSubmit { model.find(typed) }
                    if !typed.isEmpty { Button { typed = ""; writing = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.quiet).frame(width: 32, height: 44) }.buttonStyle(.plain).accessibilityLabel(tr("Borrar lo escrito")) }
                }
                .padding(.horizontal, 14).frame(minHeight: 44).background(Color.soft, in: Capsule()).padding(.horizontal, 16).padding(.vertical, 8).background(.bar)
            }
            .navigationTitle(tr("Buscar")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Listo")) { dismiss() } }
        }
        .onAppear { typed = model.searched; writing = typed.isEmpty }
        .presentationDetents([.large])
    }
}

struct PictureView: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Zoom(image: image).ignoresSafeArea().background(Color.black.ignoresSafeArea())
            .overlay(alignment: .topTrailing) { Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44).background(.regularMaterial, in: Circle()) }.padding().accessibilityLabel(tr("Cerrar la imagen")) }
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
