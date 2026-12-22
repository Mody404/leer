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
                    action("Nota", "square.and.pencil") { model.panel = .note(mark) }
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

struct FootnoteSheet: View {
    let text: String
    var body: some View {
        NavigationStack {
            ScrollView { Text(text).font(.system(.body, design: .serif)).lineSpacing(4).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(20) }
                .navigationTitle("Nota").navigationBarTitleDisplayMode(.inline)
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
            if current { Image(systemName: "book.fill").font(.caption).foregroundStyle(Color.leaf).accessibilityLabel("Estás aquí") }
        }
    }
}

struct ContentsSheet: View {
    @ObservedObject var model: ReadingModel
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var typed = ""

    var body: some View {
        NavigationStack {
            Group {
                switch tab {
                case 0: contents
                case 3: if let pdf = model as? PdfModel { Thumbnails(model: pdf) { dismiss() } }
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
                    Picker("", selection: $tab) { Text("Capítulos").tag(0); Text("Marcadores").tag(1); if model is EpubModel { Text("Subrayados").tag(2) } else { Text("Páginas").tag(3) } }.pickerStyle(.segmented)
                }
                ToolbarItem(placement: .bottomBar) {
                    if tab == 2, !model.highlights.isEmpty { ShareLink(item: Format.notes(title: model.book.title, authors: model.book.authors, marks: model.highlights)) { Label("Compartir", systemImage: "square.and.arrow.up").labelStyle(.titleAndIcon) } }
                }
                ToolbarItem(placement: .navigationBarTrailing) { if !model.trail.stops.isEmpty { jumps } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// The way back from every jump, the latest first.
    private var jumps: some View {
        Menu {
            Section("Volver a donde estabas") {
                ForEach(model.trail.stops.reversed()) { s in Button(s.label) { dismiss(); model.bars = false; model.goBack(to: s.id) } }
            }
        } label: { Image(systemName: "clock.arrow.circlepath") }
        .accessibilityLabel("Sitios anteriores")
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
                    Button { dismiss(); e.go() } label: { ContentsRow(entry: e, current: model.isCurrent(e)) }.id(e.id)
                }
            }
            .listStyle(.plain)
            .onAppear { if let now = model.toc.first(where: { model.isCurrent($0) }) { proxy.scrollTo(now.id, anchor: .center) } }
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
        .accessibilityLabel("Página \(number)").accessibilityAddTraits(current ? [.isButton, .isSelected] : .isButton)
    }
}

struct SearchSheet: View {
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

struct PictureView: View {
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
