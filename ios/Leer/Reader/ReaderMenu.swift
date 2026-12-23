import LeerCore
import SwiftUI
#if canImport(Translation)
import Translation
#endif

/// The title of the book, which opens what is used now and then and has no button of its own.
struct TitleMenu: View {
    @ObservedObject var model: ReadingModel

    var body: some View {
        Menu {
            Button { model.review() } label: { Label(tr("Repasar lo último"), systemImage: "text.quote") }
            if Translating.isPossible { Button { model.translate() } label: { Label(tr("Traducir esta página"), systemImage: "character.bubble") } }
            Button { model.asksPlace = true } label: { Label(tr("Ir a…"), systemImage: "arrow.right.to.line") }
            Divider()
            Menu {
                Picker(tr("Tema"), selection: $model.settings.theme) { ForEach(ReaderTheme.allCases) { t in Text(t.name).tag(t) } }
            } label: { Label(tr("Tema"), systemImage: "circle.lefthalf.filled") }
        } label: {
            HStack(spacing: 4) {
                Text(model.book.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
        }
        .accessibilityLabel(tr("Opciones del libro")).accessibilityValue(model.book.title)
        .modifier(Translating(text: $model.translating))
    }
}

/// The translator of the system, over the page. It says by itself what it lacks.
struct Translating: ViewModifier {
    @Binding var text: String?
    static var isPossible: Bool {
        #if canImport(Translation)
        if #available(iOS 17.4, *) { return true }
        #endif
        return false
    }
    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(iOS 17.4, *) {
            content.translationPresentation(isPresented: Binding<Bool>(get: { text != nil }, set: { if !$0 { text = nil } }), text: text ?? "")
        } else { content }
        #else
        content
        #endif
    }
}

/// What came right before the page, for someone who has been away.
struct RecapSheet: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    private var paragraphs: [String] { text.split(separator: "\n").map(String.init) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(tr("Lo que hay justo antes de esta página.")).font(.footnote).foregroundStyle(.secondary)
                    ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, p in Text(p).font(.system(.body, design: .serif)).lineSpacing(5) }
                }
                .textSelection(.enabled)
                .frame(maxWidth: 620, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 16).frame(maxWidth: .infinity)
            }
            .navigationTitle(tr("¿Por dónde ibas?")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Listo")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Asks for a page, or for how far into the book.
struct PlaceAlert: ViewModifier {
    @ObservedObject var model: ReadingModel
    @State private var typed = ""
    private var pages: Int? { (model as? PdfModel)?.pageCount }

    func body(content: Content) -> some View {
        content
            .alert(tr("Ir a…"), isPresented: $model.asksPlace) {
                TextField(pages == nil ? tr("Porcentaje") : tr("Página"), text: $typed).keyboardType(pages == nil ? .decimalPad : .numberPad)
                Button(tr("Cancelar"), role: .cancel) {}
                Button(tr("Ir")) { go() }
            } message: { Text(range) }
            .onChange(of: model.asksPlace) { on in if on { typed = "" } }
    }
    private var range: String { pages.map { tr("Una página, de la 1 a la \($0)") } ?? tr("Un porcentaje del libro, del 0 al 100") }
    private func go() { if let go = model.typedPlace(typed) { go() } else { model.say(range, for: 4) } }
}

/// Says what was taken away, and puts it back.
struct UndoPill: View {
    @ObservedObject var model: ReadingModel
    let mark: Mark
    var body: some View {
        HStack(spacing: 14) {
            Text(ReadingModel.goneText(mark))
            Button { model.putBack() } label: { Text(tr("Deshacer")).fontWeight(.semibold).underline().frame(minHeight: 44).contentShape(Rectangle()) }.buttonStyle(Springy())
        }
        .pilled()
    }
}

/// For a keyboard joined to the iPad. In the menu of the app and not on the page, where hidden buttons would repeat the names of the real ones.
/// The pages of an epub already turn with the arrows by themselves.
struct Keys: View {
    @ObservedObject var model: ReadingModel
    /// Someone may be writing: then arrows and spaces are theirs.
    private var free: Bool { model.panel == nil && !model.asksPlace && !model.ending && !((model as? PdfModel)?.writing ?? false) }
    var body: some View {
        Group {
            Button(tr("Buscar en el libro")) { model.panel = .search }.keyboardShortcut("f", modifiers: .command)
            Button(tr("Capítulos")) { model.panel = .contents }.keyboardShortcut("t", modifiers: .command)
            Button(tr("Marcador")) { model.toggleBookmark() }.keyboardShortcut("d", modifiers: .command)
            Button(tr("Ir a…")) { model.asksPlace = true }.keyboardShortcut("g", modifiers: [.command, .option])
            Button(tr("Ajustes de lectura")) { model.panel = .settings }.keyboardShortcut(",", modifiers: .command)
            if model is PdfModel, model.settings.wholePages, free {
                Button(model.readsLeftward ? tr("Página anterior") : tr("Página siguiente")) { model.turn(onward: !model.readsLeftward) }.keyboardShortcut(.rightArrow, modifiers: [])
                Button(model.readsLeftward ? tr("Página siguiente") : tr("Página anterior")) { model.turn(onward: model.readsLeftward) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button(tr("Página siguiente")) { model.turn(onward: true) }.keyboardShortcut(.space, modifiers: [])
            }
        }
        .disabled(!free)
    }
}
