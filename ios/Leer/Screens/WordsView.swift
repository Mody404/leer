import LeerCore
import SwiftUI
import UIKit

/// The words saved while reading.
struct WordsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var words: [Word] = []
    @State private var ready = false
    @State private var typed = ""
    @State private var onlyNew = false
    @State private var reviewing = false
    @State private var meaning: Term?
    @State private var file: URL?

    private var toReview: [Word] { words.filter { !$0.known } }
    private var shown: [Word] {
        words.filter { w in
            if onlyNew, w.known { return false }
            let wanted = typed.trimmingCharacters(in: .whitespacesAndNewlines)
            return wanted.isEmpty || "\(w.text) \(w.sentence) \(w.bookTitle)".localizedStandardContains(wanted)
        }
    }

    var body: some View {
        let shown = self.shown // once, and not for each part of the screen
        return List {
            if !words.isEmpty {
                Section {
                    Button { reviewing = true } label: { Label(toReview.isEmpty ? tr("Te las sabes todas") : toReview.count == 1 ? tr("Repasar 1 palabra") : tr("Repasar \(toReview.count) palabras"), systemImage: "rectangle.on.rectangle.angled").frame(maxWidth: .infinity) }
                        .buttonStyle(Filled()).disabled(toReview.isEmpty)
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            Section {
                ForEach(shown) { w in row(w) }
            } footer: { if !words.isEmpty { Text(tr("Las tendrás en todos tus dispositivos.")) } }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .overlay {
            if ready && words.isEmpty { Blank(icon: "character.book.closed", title: tr("Aún no has guardado palabras"), text: tr("Al leer, mantén el dedo sobre una palabra y guárdala para repasarla aquí.")) }
            else if ready && shown.isEmpty { Blank(icon: "magnifyingglass", title: tr("Nada por aquí")).allowsHitTesting(false) }
        }
        .searchable(text: $typed, prompt: Text(tr("Buscar en tus palabras")))
        .navigationTitle(tr("Mis palabras"))
        .toolbar {
            if !words.isEmpty {
                Menu {
                    Toggle(tr("Solo las que no me sé"), isOn: $onlyNew).toggleStyle(.automatic) // in a menu, the mark of the system
                    if let file { ShareLink(item: file) { Label(tr("Exportar todas"), systemImage: "square.and.arrow.up") } }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel(tr("Filtrar y exportar"))
            }
        }
        .sheet(isPresented: $reviewing, onDismiss: { Task { await load() } }) { ReviewView(words: toReview.shuffled()).tint(Color.ink) }
        .sheet(item: $meaning) { t in Definition(term: t.id).ignoresSafeArea() }
        .task(id: model.changes) { await load() }
    }

    private func row(_ w: Word) -> some View {
        Button { meaning = Term(id: w.text) } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(w.text).font(.title(.headline)).foregroundStyle(Color.ink)
                    Spacer()
                    if w.known { Image(systemName: "checkmark").font(.footnote).foregroundStyle(Color.leaf).accessibilityLabel(tr("Me la sé")) }
                }
                if !w.sentence.isEmpty { Text(w.sentence).font(.system(.subheadline, design: .serif)).foregroundStyle(Color.ink).lineLimit(4).multilineTextAlignment(.leading) }
                Text(w.bookTitle).font(.caption).foregroundStyle(Color.quiet).lineLimit(1)
            }
            .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint(tr("Muestra lo que significa"))
        .swipeActions {
            Button(tr("Borrar"), role: .destructive) { change { await $0.removeWord(w.id) } }
            Button(w.known ? tr("Repasar") : tr("Me la sé")) { change { await $0.setWordKnown(w.id, !w.known) } }.tint(Color.leaf)
        }
        .contextMenu {
            Button { change { await $0.setWordKnown(w.id, !w.known) } } label: { Label(w.known ? tr("Volver a repasarla") : tr("Me la sé"), systemImage: w.known ? "arrow.uturn.backward" : "checkmark") }
            Button { UIPasteboard.general.string = w.text; Haptic.tap() } label: { Label(tr("Copiar"), systemImage: "doc.on.doc") }
            MenuErase(text: tr("Borrar")) { change { await $0.removeWord(w.id) } }
        }
    }

    private func change(_ work: @escaping (Store) async -> Void) {
        Task { if let store = model.store { await work(store); await load() } }
    }
    private func load() async {
        words = await model.store?.words() ?? []
        ready = true
        // Not here: with many words it takes a while, and the screen would stop.
        let all = words, to = FileManager.default.temporaryDirectory.appendingPathComponent(tr("Mis palabras.md"))
        let done = await Task.detached(priority: .utility) {
            let list: [(text: String, sentence: String, book: String)] = all.map { (text: $0.text, sentence: $0.sentence, book: $0.bookTitle) }
            do { try Data(Notes.words(list).utf8).write(to: to, options: .atomic); return true } catch { return false }
        }.value
        file = done ? to : nil
    }
}
struct Term: Identifiable { let id: String }

/// What the dictionaries of the device say.
struct Definition: UIViewControllerRepresentable {
    let term: String
    func makeUIViewController(context: Context) -> UIReferenceLibraryViewController { UIReferenceLibraryViewController(term: term) }
    func updateUIViewController(_ c: UIReferenceLibraryViewController, context: Context) {}
}

/// One word after another: think what it means, look, and say whether it was known.
struct ReviewView: View {
    /// Kept from the start: whoever opens this mixes them anew each time it is drawn.
    @State private var words: [Word]
    init(words: [Word]) { _words = State(initialValue: words) }
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var at = 0
    @State private var open = false
    @State private var learnt = 0
    @State private var meaning: Term?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 26) {
                    if at < words.count { card(words[at]) } else { end }
                }
                .frame(maxWidth: 480).padding(24).frame(maxWidth: .infinity)
            }
            .background(Color.page)
            .navigationTitle(at < words.count ? tr("\(at + 1) de \(words.count)") : tr("Repaso")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Listo")) { dismiss() } } }
            .sheet(item: $meaning) { t in Definition(term: t.id).ignoresSafeArea() }
        }
    }

    @ViewBuilder private func card(_ w: Word) -> some View {
        Text(w.text).font(.title(.largeTitle)).foregroundStyle(Color.ink).multilineTextAlignment(.center).padding(.top, 30)
        if open {
            VStack(spacing: 14) {
                if !w.sentence.isEmpty { Text("«\(w.sentence)»").font(.system(.body, design: .serif)).multilineTextAlignment(.center) }
                Text(w.bookTitle).font(.footnote).foregroundStyle(Color.quiet)
                Button(tr("Ver qué significa")) { meaning = Term(id: w.text) }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .card()
            VStack(spacing: 12) {
                Button { next(w, known: true) } label: { Text(tr("Me la sé")).frame(maxWidth: .infinity) }.buttonStyle(Filled())
                Button { next(w, known: false) } label: { Text(tr("Repasar otro día")).frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true))
            }
        } else {
            Text(tr("¿Recuerdas qué significa?")).font(.subheadline).foregroundStyle(Color.quiet)
            Button { withAnimation(.easeOut(duration: 0.2)) { open = true } } label: { Text(tr("Mostrar")).frame(maxWidth: .infinity) }.buttonStyle(Filled())
        }
    }
    private var end: some View {
        Blank(icon: "checkmark", title: tr("Repaso terminado"), text: learnt == 0 ? tr("Las palabras siguen ahí para otro día.") : learnt == 1 ? tr("Ya te sabes 1 más.") : tr("Ya te sabes \(learnt) más.")) {
            Button(tr("Cerrar")) { dismiss() }.buttonStyle(Filled()).padding(.top, 8)
        }
    }
    private func next(_ w: Word, known: Bool) {
        if known { learnt += 1; Task { [store = model.store] in await store?.setWordKnown(w.id, true) } }
        Haptic.tap()
        withAnimation(.easeOut(duration: 0.2)) { open = false; at += 1 }
    }
}
