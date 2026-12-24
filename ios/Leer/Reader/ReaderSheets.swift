import LeerCore
import SwiftUI
import UIKit

struct MarkSheet: View {
    let model: ReadingModel
    @State var mark: Mark
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @State private var card: Image?
    @Namespace private var ring
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(mark.text ?? "").font(.system(.callout, design: .serif)).lineLimit(3)
                if let n = mark.note, !n.isEmpty { Text(n).font(.subheadline).foregroundStyle(.secondary) }
                HStack {
                    ForEach(HighlightColor.allCases, id: \.self) { c in
                        Button { mark.color = c; UserDefaults.standard.set(c.rawValue, forKey: "color"); model.put(mark) } label: {
                            Circle().fill(Color(rgb: c.rgb)).frame(width: 36, height: 36)
                                .overlay { Ring(on: mark.color == c, name: "color", space: ring, shape: Circle(), width: 2).padding(-5) }
                                .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
                        }.buttonStyle(Springy()).accessibilityLabel(tr("Color \(c.spoken)")).accessibilityAddTraits(mark.color == c ? .isSelected : [])
                    }
                }
                if mark.location.hasPrefix("{") {
                    ScrollViewReader { strip in ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(HighlightStyle.allCases, id: \.self) { s in
                                Button { mark.style = s; withAnimation(still ? nil : Motion.place) { strip.scrollTo(s, anchor: .center) }; UserDefaults.standard.set(s.rawValue, forKey: "estilo"); model.put(mark) } label: {
                                    VStack(spacing: 8) { StyleSample(style: s, color: mark.color ?? .amarillo); Text(s.name).font(.caption2) }
                                        .padding(.horizontal, 10).frame(minWidth: 78, minHeight: 66)
                                        .background { RoundedRectangle(cornerRadius: 12).strokeBorder(Color.gray.opacity(0.3), lineWidth: 1) }
                                        .overlay { Ring(on: mark.style == s, name: "estilo", space: ring, shape: RoundedRectangle(cornerRadius: 12), width: 2) }.contentShape(Rectangle())
                                }.buttonStyle(Springy()).accessibilityLabel(tr("Estilo \(s.name)")).accessibilityAddTraits(mark.style == s ? .isSelected : []).id(s)
                            }
                        }.padding(.horizontal, 24)
                    }.padding(.horizontal, -24)
                    // There are more than fit: the one it has must be in sight.
                    .onAppear { strip.scrollTo(mark.style, anchor: .center) } }
                }
                HStack(spacing: 8) {
                    action(tr("Nota"), "square.and.pencil") { model.panel = .note(mark) }
                    Menu {
                        Button(tr("Solo el texto")) { copy(mark.text ?? "") }
                        Button(tr("Con el libro y el autor")) { copy(Passage.quote(mark.text ?? "", title: model.book.title, authors: model.book.authors)) }
                    } label: { label(tr("Copiar"), "doc.on.doc") }.buttonStyle(.plain).accessibilityLabel(tr("Copiar"))
                    // Its place is kept while the picture is made, or the others would jump aside.
                    if let card { ShareLink(item: card, preview: SharePreview(model.book.title, image: card)) { label(tr("Imagen"), "photo") }.buttonStyle(Springy()) } else { label(tr("Imagen"), "photo").opacity(0.4).accessibilityHidden(true) }
                    action(tr("Quitar"), "trash") { model.takeAway(mark); dismiss() }.foregroundStyle(Color.eraseOnBar)
                }
            }
            .padding(24)
            .animation(still ? nil : Motion.place, value: mark.color).animation(still ? nil : Motion.place, value: mark.style)
        }
        .presentationDetents([.height(370), .large]).presentationDragIndicator(.visible)
        // Drawing it takes a moment, and the sheet is still coming up.
        .task { try? await Task.sleep(for: .milliseconds(450)); if !Task.isCancelled { card = QuoteCard.picture(text: mark.text ?? "", book: model.book, dark: scheme == .dark) } }
    }
    private func copy(_ text: String) { UIPasteboard.general.string = text; dismiss(); model.say(tr("Copiado")) }
    private func label(_ title: String, _ icon: String) -> some View { VStack(spacing: 6) { Image(systemName: icon).font(.title3).frame(height: 26); Text(title).font(.caption).multilineTextAlignment(.center) }.frame(maxWidth: .infinity, minHeight: 52, alignment: .top).padding(.vertical, 10).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle()) }
    private func action(_ title: String, _ icon: String, _ run: @escaping () -> Void) -> some View { Button(action: run) { label(title, icon) }.buttonStyle(Springy()) }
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
                Section { Text(mark.text ?? "").font(.system(.callout, design: .serif)).foregroundStyle(.secondary).lineLimit(4) }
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
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView { Text(text).font(.system(.body, design: .serif)).lineSpacing(4).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(20) }
                .navigationTitle(tr("Nota")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Listo")) { dismiss() } } }
        }
        .presentationDetents([.fraction(0.3), .medium, .large])
    }
}

private struct ContentsRow: View {
    let entry: TocEntry, current: Bool
    /// Its page or, where there are none, how far into the book it is.
    let place: String
    var body: some View {
        HStack(spacing: 12) {
            Text(entry.title).fontWeight(current ? .semibold : .regular).foregroundStyle(entry.depth > 0 && !current ? Color.secondary : Color.primary).padding(.leading, CGFloat(min(entry.depth, 4)) * 16)
            Spacer(minLength: 0)
            if current { Image(systemName: "book.fill").font(.caption).foregroundStyle(Color.leafOnBar).accessibilityLabel(tr("Estás aquí")) }
            Text(place).font(.footnote).monospacedDigit().foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .frame(minHeight: 32).contentShape(Rectangle())
    }
}

/// Where there is nothing, and how to have something. In the colours of the system, like all the sheets here.
private struct Nothing: View {
    let icon: String, text: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 30, weight: .light)).accessibilityHidden(true)
            Text(text).font(.subheadline).multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary).frame(maxWidth: 360).padding(32)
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
    @State private var sought = ""
    @State private var colour: HighlightColor?
    @FocusState private var seeking: Bool
    @Namespace private var ring
    @Environment(\.accessibilityReduceMotion) private var still

    private var colours: [HighlightColor] { HighlightColor.allCases.filter { c in model.highlights.contains { $0.color == c } } }
    private var bookmarks: [Mark] { Passage.found(model.ordered.bookmarks, sought) }
    /// A colour whose last highlight has gone must not leave the list empty with nothing to press.
    private var highlights: [Mark] { Passage.found(model.ordered.highlights, sought, color: colours.contains { $0 == colour } ? colour : nil) }
    private var many: Bool { (tab == 1 ? model.bookmarks.count : tab == 2 ? model.highlights.count : 0) >= 8 || (!sought.isEmpty && (tab == 1 || tab == 2)) }

    var body: some View {
        NavigationStack {
            Group {
                switch tab {
                case 0: contents
                case 3: if let pdf = model as? PdfModel { Thumbnails(model: pdf) { dismiss() } }
                case 1:
                    list(bookmarks, empty: model.bookmarks.isEmpty ? tr("No has puesto ningún marcador") : tr("Nada con «\(sought)»"), named: true) { m in
                        let at: String = model.whereabouts(m)
                        HStack {
                            Text(m.label.isEmpty ? tr("Marcador") : m.label)
                            Spacer()
                            if at != m.label { Text(at).font(.footnote).monospacedDigit().foregroundStyle(.secondary) }
                        }
                        .contentShape(Rectangle())
                    }
                default:
                    list(highlights, empty: !model.highlights.isEmpty ? tr("Nada con «\(sought)»") : tr("Mantén el dedo sobre el texto para subrayarlo") + (model is PdfModel ? tr(". En las páginas que son fotos escaneadas no se puede.") : "")) { m in
                        HStack(alignment: .top, spacing: 12) {
                            Capsule().fill(Color(rgb: (m.color ?? .amarillo).rgb)).frame(width: 4)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(m.text ?? "").font(.system(.callout, design: .serif)).lineLimit(5)
                                if let n = m.note, !n.isEmpty { Text(n).font(.footnote).foregroundStyle(.secondary) }
                                if !m.label.isEmpty { Text(m.label).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
            }
            .navigationTitle(tr("Índice")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .bottomBar) {
                    if tab == 2, !highlights.isEmpty { ShareLink(item: Format.notes(title: model.book.title, authors: model.book.authors, marks: highlights)) { Label(tr("Compartir"), systemImage: "square.and.arrow.up").labelStyle(.titleAndIcon) } }
                }
                ToolbarItem(placement: .navigationBarTrailing) { if !model.trail.stops.isEmpty { jumps } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Listo")) { dismiss() } }
            }
            // Four do not fit beside the title.
            .safeAreaInset(edge: .top, spacing: 0) { finder }
            .safeAreaInset(edge: .bottom, spacing: 0) { undo }
            .alert(tr("Nombre del marcador"), isPresented: Binding<Bool>(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
                TextField(tr("Nombre"), text: $name)
                Button(tr("Cancelar"), role: .cancel) {}
                Button(tr("Guardar")) { [naming] in if let m = naming { model.name(m, name) } }
            }
        }
        .task { furthest = await model.furthestAhead() }
        .onChange(of: tab) { _ in sought = "" }
        .presentationDetents([.medium, .large])
    }

    private var finder: some View {
        VStack(spacing: 8) {
            Picker(tr("Qué ver"), selection: $tab) { Text(tr("Capítulos")).tag(0); Text(tr("Marcadores")).tag(1); Text(tr("Subrayados")).tag(2); if model is PdfModel { Text(tr("Páginas")).tag(3) } }
                .pickerStyle(.segmented)
            if many { SearchBox(title: tab == 1 ? tr("Buscar en tus marcadores") : tr("Buscar en tus subrayados"), typed: $sought, writing: $seeking) }
            if tab == 2, colours.count > 1 { palette }
        }
        .padding(.horizontal, 16).padding(.vertical, 8).background(.bar)
    }
    /// The same colour again shows them all.
    private var palette: some View {
        HStack(spacing: 4) {
            ForEach(colours, id: \.self) { c in
                let on: Bool = colour == c
                Button { colour = on ? nil : c } label: {
                    Circle().fill(Color(rgb: c.rgb)).frame(width: 24, height: 24)
                        .overlay { Ring(on: on, name: "filtro", space: ring, shape: Circle(), width: 2).padding(-4) }
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(Springy())
                .accessibilityLabel(tr("Solo los de color \(c.spoken)")).accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .animation(still ? nil : Motion.place, value: colour)
    }
    /// The one over the page lies behind this sheet.
    private var undo: some View {
        ZStack { if let m = model.removed { UndoPill(model: model, mark: m).padding(.bottom, 8).transition(still ? .opacity : .scale(scale: 0.92).combined(with: .opacity)) } }
            .frame(maxWidth: .infinity).animation(still ? .easeOut(duration: 0.2) : Motion.place, value: model.removed?.id)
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
        let here: Int? = model.currentEntry, pdf: PdfModel? = model as? PdfModel
        return ScrollViewReader { proxy in
            List {
                if let pdf {
                    HStack {
                        TextField(tr("Ir a la página (1–\(pdf.pageCount))"), text: $typed).keyboardType(.numberPad)
                        Button(tr("Ir")) { if let n = Int(typed), n >= 1, n <= pdf.pageCount { dismiss(); model.jump(to: String(n)) } }.disabled(Int(typed) == nil)
                    }
                    .listRowBackground(Color.clear)
                }
                if let f = furthest {
                    Button { dismiss(); model.jump(toRead: f) } label: {
                        HStack {
                            Label(tr("Ir a lo más lejos que has leído"), systemImage: "arrow.right.to.line")
                            Spacer()
                            Text(Format.percent(f.progress)).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    .listRowBackground(Color.clear)
                }
                if model.toc.isEmpty { Text(model.tocReady ? tr("Este libro no trae índice") : tr("Cargando…")).foregroundStyle(.secondary).listRowBackground(Color.clear) }
                ForEach(model.toc) { e in
                    Button { dismiss(); e.go() } label: { ContentsRow(entry: e, current: e.id == here, place: Self.place(e, pages: pdf?.pageCount)) }.id(e.id)
                }
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .onAppear { show(proxy) }
            // It may be opened before they have been read.
            .onChange(of: model.tocReady) { _ in show(proxy) }
        }
    }

    private static func place(_ e: TocEntry, pages: Int?) -> String {
        guard let s = e.start else { return "" }
        return pages.map { String(Int((s * Double($0)).rounded())) } ?? Format.percent(s)
    }
    private func show(_ proxy: ScrollViewProxy) { if let now = model.currentEntry { proxy.scrollTo(now, anchor: .center) } }

    private func list(_ marks: [Mark], empty: String, named: Bool = false, @ViewBuilder _ row: @escaping (Mark) -> some View) -> some View {
        List {
            ForEach(marks) { m in Button { dismiss(); model.jump(to: m.location, text: m.text) } label: { row(m) }.buttonStyle(Pressed())
                .swipeActions(edge: .leading) { if named { Button(tr("Nombre")) { name = m.label; naming = m }.tint(Color.leafOnBar) } }
                .contextMenu { if named { Button { name = m.label; naming = m } label: { Label(tr("Cambiar el nombre"), systemImage: "pencil") } } }
            }
                .onDelete { for m in $0.map({ marks[$0] }) { model.takeAway(m) } }
                // Or, over the glass of the sheet, the rows would be white strips with grey below.
                .listRowBackground(Color.clear)
        }
        .listStyle(.plain)
        .overlay { if marks.isEmpty { Nothing(icon: !sought.isEmpty ? "magnifyingglass" : named ? "bookmark" : "highlighter", text: empty) } }
    }
}

/// Every page of a PDF in small, to find one by its looks.
private struct Thumbnails: View {
    @ObservedObject var model: PdfModel
    let done: () -> Void
    private let columns = [GridItem(.adaptive(minimum: 92, maximum: 150), spacing: 14)]
    @State private var pictures = Pictures()

    var body: some View {
        let here: Int = model.page
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(1...max(1, model.pageCount), id: \.self) { n in
                        Button { done(); if n != here { model.jump(to: String(n)) } } label: { Thumbnail(desk: model.desk, pictures: pictures, number: n, current: n == here) }
                            .buttonStyle(Pressed()).id(n)
                    }
                }
                .padding(16)
            }
            .onAppear { proxy.scrollTo(here, anchor: .center) }
        }
    }
}

/// The small pages seen lately. The rest are let go: those of a book of a thousand pages would take hundreds of megabytes.
private final class Pictures {
    private let cache = NSCache<NSNumber, UIImage>()
    init() { cache.countLimit = 90 }
    subscript(_ n: Int) -> UIImage? {
        get { cache.object(forKey: NSNumber(value: n)) }
        set { if let newValue { cache.setObject(newValue, forKey: NSNumber(value: n)) } }
    }
}

private struct Thumbnail: View {
    let desk: PdfDesk, pictures: Pictures, number: Int, current: Bool
    @State private var image: UIImage?
    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if let image { Image(uiImage: image).resizable().scaledToFit() } else { Color(uiColor: .secondarySystemFill).aspectRatio(0.72, contentMode: .fit) }
            }
            .frame(height: 140)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(current ? Color.leafOnBar : Color.gray.opacity(0.3), lineWidth: current ? 3 : 1))
            Text(String(number)).font(.caption2).monospacedDigit().foregroundStyle(current ? Color.primary : Color.secondary)
        }
        .task(id: number) {
            if let ready = pictures[number] { image = ready; return }
            // One only passed by is not worth drawing.
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled, let new = await desk.picture(number - 1, size: CGSize(width: 280, height: 380)) else { return }
            pictures[number] = new
            if !Task.isCancelled { image = new }
        }
        .onDisappear { image = nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tr("Página \(number)")).accessibilityAddTraits(current ? [.isButton, .isSelected] : .isButton)
    }
}

/// Where a name has come up so far: who someone was, without a word of what is still to come.
/// The people and places up to this page. Each leads to where it has come up.
struct NamesSheet: View {
    @ObservedObject var model: ReadingModel
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    private var german: Bool { model.tongue?.lowercased().hasPrefix("de") == true }
    private var shown: [Passage.Name] { let q = typed.trimmingCharacters(in: .whitespaces); return (model.names ?? []).filter { q.isEmpty || $0.text.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }

    var body: some View {
        NavigationStack {
            List {
                if !shown.isEmpty {
                    Text(tr("Los que han salido hasta esta página. Toca uno para recordar quién es.")).font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                ForEach(shown) { n in
                    Button { model.whoIs(n.text) } label: {
                        HStack {
                            Text(n.text).font(.system(.body, design: .serif)).foregroundStyle(Color.ink)
                            Spacer()
                            Text(n.times.formatted(.number.locale(Language.locale))).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                        }
                        .frame(minHeight: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(Pressed())
                }
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .overlay {
                if model.names == nil { VStack(spacing: 12) { ProgressView(); Text(tr("Leyendo lo que llevas…")).font(.footnote).foregroundStyle(.secondary) } }
                else if model.names?.isEmpty == true { Nothing(icon: "person.2", text: german ? tr("En alemán todos los sustantivos van en mayúscula, y no se distinguen los nombres.") : tr("Aún no hay nombres que enseñar")) }
            }
            .navigationTitle(tr("Personajes y lugares")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Listo")) { dismiss() } } }
            .searchable(text: $typed, placement: .navigationBarDrawer(displayMode: .automatic))
        }
        .onDisappear { model.stopNaming() }
        .presentationDetents([.medium, .large])
    }
}

struct WhoSheet: View {
    @ObservedObject var model: ReadingModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if !model.mentions.isEmpty {
                    Text(tr("Desde el principio hasta esta página. Lo que viene después no se mira.")).font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                ForEach(model.mentions) { h in
                    Button { dismiss(); h.go() } label: { HitRow(hit: h) }.buttonStyle(Pressed())
                }
                .listRowBackground(Color.clear)
                if model.asking { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) } else if model.mentions.count >= 200 {
                    Text(tr("Solo se muestran las 200 primeras veces.")).font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .overlay { if !model.asking, model.mentions.isEmpty { Nothing(icon: "person", text: tr("«\(model.askedName)» no ha salido hasta esta página")) } }
            .navigationTitle(model.askedName).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Listo")) { dismiss() } } }
        }
        .onDisappear { model.stopAsking() }
        .presentationDetents([.medium, .large])
    }
}

private struct HitRow: View {
    let hit: Hit
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            (Text("…\(hit.before)") + Text(hit.match).bold().foregroundColor(.leafOnBar) + Text("\(hit.after)…")).font(.system(.callout, design: .serif)).lineLimit(3)
            if !hit.place.isEmpty { Text(hit.place).font(.caption).foregroundStyle(.secondary) }
        }
    }
}

private struct SearchBox: View {
    let title: String
    @Binding var typed: String
    @FocusState.Binding var writing: Bool
    var find: () -> Void = {}
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
            TextField(title, text: $typed).focused($writing).submitLabel(.search).autocorrectionDisabled().onSubmit(find)
            if !typed.isEmpty { Button { typed = ""; writing = true } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(Springy()).padding(.trailing, -10).accessibilityLabel(tr("Borrar lo escrito")) }
        }
        .padding(.horizontal, 14).frame(minHeight: 44).background(Color(uiColor: .secondarySystemFill), in: Capsule())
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
                    Button { dismiss(); h.go() } label: { HitRow(hit: h) }.buttonStyle(Pressed())
                }
                .listRowBackground(Color.clear)
                if model.searching { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
            }
            .listStyle(.plain)
            .overlay { if !model.searched.isEmpty, !model.searching, model.hits.isEmpty { Nothing(icon: "magnifyingglass", text: tr("Nada con «\(model.searched)»") + (model is PdfModel ? tr(". Si las páginas son fotos escaneadas, no se puede buscar en ellas.") : "")) } }
            // Not the system's: while it is in use it takes away the button that closes this.
            .safeAreaInset(edge: .top, spacing: 0) {
                SearchBox(title: tr("Buscar en el libro"), typed: $typed, writing: $writing) { model.find(typed) }.padding(.horizontal, 16).padding(.vertical, 8).background(.bar)
            }
            .navigationTitle(tr("Buscar")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Listo")) { dismiss() } } }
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
            .overlay(alignment: .topTrailing) { Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).foregroundStyle(Color.primary).frame(width: 44, height: 44).background(.regularMaterial, in: Circle()) }.buttonStyle(Springy()).padding().accessibilityLabel(tr("Cerrar la imagen")) }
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
