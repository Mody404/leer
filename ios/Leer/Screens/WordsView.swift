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
            return typed.isEmpty || "\(w.text) \(w.sentence) \(w.bookTitle)".localizedStandardContains(typed)
        }
    }

    var body: some View {
        List {
            if !words.isEmpty {
                Section {
                    Button { reviewing = true } label: { Label(toReview.isEmpty ? "Te las sabes todas" : toReview.count == 1 ? "Repasar 1 palabra" : "Repasar \(toReview.count) palabras", systemImage: "rectangle.on.rectangle.angled").frame(maxWidth: .infinity) }
                        .buttonStyle(Filled()).disabled(toReview.isEmpty)
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            Section {
                ForEach(shown) { w in row(w) }
            } footer: { if !words.isEmpty { Text("Las tendrás en todos tus dispositivos.") } }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .overlay {
            if ready && words.isEmpty { Blank(icon: "character.book.closed", title: "Aún no has guardado palabras", text: "Al leer, mantén el dedo sobre una palabra y guárdala para repasarla aquí.") }
            else if ready && shown.isEmpty { Blank(icon: "magnifyingglass", title: "Nada por aquí").allowsHitTesting(false) }
        }
        .searchable(text: $typed, prompt: Text("Buscar en tus palabras"))
        .navigationTitle("Mis palabras")
        .toolbar {
            if !words.isEmpty {
                Menu {
                    Toggle("Solo las que no me sé", isOn: $onlyNew)
                    if let file { ShareLink(item: file) { Label("Exportar todas", systemImage: "square.and.arrow.up") } }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Filtrar y exportar")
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
                    if w.known { Image(systemName: "checkmark").font(.footnote).foregroundStyle(Color.leaf).accessibilityLabel("Me la sé") }
                }
                if !w.sentence.isEmpty { Text(w.sentence).font(.system(.subheadline, design: .serif)).foregroundStyle(Color.ink).lineLimit(4).multilineTextAlignment(.leading) }
                Text(w.bookTitle).font(.caption).foregroundStyle(Color.quiet).lineLimit(1)
            }
            .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityHint("Muestra lo que significa")
        .swipeActions {
            Button("Borrar", role: .destructive) { change { await $0.removeWord(w.id) } }
            Button(w.known ? "Repasar" : "Me la sé") { change { await $0.setWordKnown(w.id, !w.known) } }.tint(Color.leaf)
        }
        .contextMenu {
            Button { change { await $0.setWordKnown(w.id, !w.known) } } label: { Label(w.known ? "Volver a repasarla" : "Me la sé", systemImage: w.known ? "arrow.uturn.backward" : "checkmark") }
            Button(role: .destructive) { change { await $0.removeWord(w.id) } } label: { Label("Borrar", systemImage: "trash") }
        }
    }

    private func change(_ work: @escaping (Store) async -> Void) {
        Task { if let store = model.store { await work(store); await load() } }
    }
    private func load() async {
        words = await model.store?.words() ?? []
        ready = true
        let all: [(text: String, sentence: String, book: String)] = words.map { (text: $0.text, sentence: $0.sentence, book: $0.bookTitle) }
        let to = FileManager.default.temporaryDirectory.appendingPathComponent("Mis palabras.md")
        do { try Data(Notes.words(all).utf8).write(to: to, options: .atomic); file = to } catch { file = nil }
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
    let words: [Word]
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
            .navigationTitle(at < words.count ? "\(at + 1) de \(words.count)" : "Repaso").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .sheet(item: $meaning) { t in Definition(term: t.id).ignoresSafeArea() }
        }
    }

    @ViewBuilder private func card(_ w: Word) -> some View {
        Text(w.text).font(.title(.largeTitle)).foregroundStyle(Color.ink).multilineTextAlignment(.center).padding(.top, 30)
        if open {
            VStack(spacing: 14) {
                if !w.sentence.isEmpty { Text("«\(w.sentence)»").font(.system(.body, design: .serif)).multilineTextAlignment(.center) }
                Text(w.bookTitle).font(.footnote).foregroundStyle(Color.quiet)
                Button("Ver qué significa") { meaning = Term(id: w.text) }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
            }
            .card()
            VStack(spacing: 12) {
                Button { next(w, known: true) } label: { Text("Me la sé").frame(maxWidth: .infinity) }.buttonStyle(Filled())
                Button { next(w, known: false) } label: { Text("Repasar otro día").frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true))
            }
        } else {
            Text("¿Recuerdas qué significa?").font(.subheadline).foregroundStyle(Color.quiet)
            Button { withAnimation(.easeOut(duration: 0.2)) { open = true } } label: { Text("Mostrar").frame(maxWidth: .infinity) }.buttonStyle(Filled())
        }
    }
    private var end: some View {
        Blank(icon: "checkmark", title: "Repaso terminado", text: learnt == 0 ? "Las palabras siguen ahí para otro día." : learnt == 1 ? "Ya te sabes 1 más." : "Ya te sabes \(learnt) más.") {
            Button("Cerrar") { dismiss() }.buttonStyle(Filled()).padding(.top, 8)
        }
    }
    private func next(_ w: Word, known: Bool) {
        if known { learnt += 1; Task { [store = model.store] in await store?.setWordKnown(w.id, true) } }
        Haptic.tap()
        withAnimation(.easeOut(duration: 0.2)) { open = false; at += 1 }
    }
}
