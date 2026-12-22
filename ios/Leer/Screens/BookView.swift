import LeerCore
import SwiftUI

struct BookView: View {
    let summary: Book
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: Downloads
    @State private var full: Book?
    @State private var progress = 0.0
    @State private var finished = false
    @State private var problem = ""
    @State private var removing = false

    private var book: Book { full ?? downloads.items.first { $0.id == summary.id }?.book ?? summary }
    private var started: Bool { progress > 0 && !finished }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Cover(book: book, width: 168).padding(.top, 8)
                VStack(spacing: 6) {
                    Text(book.title).font(.title(.title2).weight(.medium)).foregroundStyle(Color.ink).multilineTextAlignment(.center)
                    ForEach(book.authors, id: \.self) { a in NavigationLink(value: Shelf(title: a, author: a)) { Text(a).underline(color: Color.soft) } }
                    HStack(spacing: 14) {
                        if !book.category.isEmpty { NavigationLink(value: Shelf(title: book.category, category: book.category)) { Label(book.category, systemImage: "folder") } }
                        if let s = book.series { NavigationLink(value: Shelf(title: s, series: s)) { Label(s, systemImage: "square.stack") } }
                    }
                    .font(.footnote).lineLimit(1)
                }
                .foregroundStyle(Color.quiet)
                if progress > 0 || finished {
                    VStack(spacing: 6) { Meter(value: finished ? 1 : progress); Text(finished ? "Terminado" : "Leído: \(Format.percent(progress))").font(.footnote).foregroundStyle(Color.quiet) }.frame(maxWidth: 260)
                }
                HStack(spacing: 12) {
                    Button { model.reading = book } label: { Label(started ? "Continuar" : "Leer", systemImage: "book.fill").frame(maxWidth: .infinity) }.buttonStyle(Filled())
                    downloadButton
                }
                .frame(maxWidth: 420)
                if !problem.isEmpty { Text(problem).font(.subheadline).foregroundStyle(.red) }
                if let text = book.description, !text.isEmpty { Text(Note.text(text)).font(.system(.body, design: .serif)).lineSpacing(4).textSelection(.enabled).card() }
                Text(["\(book.format.rawValue.uppercased())", book.sizeBytes.map(Format.size), book.year].compactMap { $0 }.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet)
            }
            .frame(maxWidth: 620).padding(20).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button { Task { await mark(!finished) } } label: { Label(finished ? "Marcar como no leído" : "Marcar como terminado", systemImage: finished ? "arrow.uturn.backward" : "checkmark") }
            } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel("Más opciones")
        }
        .confirmationDialog("¿Quitar la descarga?", isPresented: $removing, titleVisibility: .visible) { Button("Quitar descarga", role: .destructive) { downloads.remove(summary.id) } } message: { Text("Podrás volver a descargarlo. Tu progreso y tus subrayados no se borran.") }
        .task(id: model.changes) { await load() }
    }

    @ViewBuilder private var downloadButton: some View {
        if let fraction = downloads.busy[summary.id] {
            Button {} label: { Text("\(Int(fraction * 100)) %").monospacedDigit().frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true)).disabled(true)
        } else if downloads.has(summary.id) {
            Button { removing = true } label: { Label("Descargado", systemImage: "checkmark").frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true))
        } else {
            Button { Task { await keep() } } label: { Label("Descargar", systemImage: "arrow.down").frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true))
        }
    }

    private func keep() async {
        problem = ""
        do { try await downloads.keep(book) } catch {
            let full = (error as? CocoaError)?.code == .fileWriteOutOfSpace
            problem = full ? "No queda espacio en el dispositivo" : (error as? APIError)?.message ?? "No se ha podido descargar. Inténtalo de nuevo."
        }
    }

    private func load() async {
        do { full = try await model.api?.book(summary.id) } catch {
            if (error as? APIError)?.status == 401 { _ = model.message(error) }
        }
        let mine = await model.store?.position(summary.id)
        // A position this device has not sent yet is newer than anything the server knows.
        let unsent = await model.store?.isDirty(summary.id) ?? false
        let useMine = mine != nil && (book.progress == nil || unsent)
        progress = (useMine ? mine?.progress : book.progress) ?? 0
        finished = (useMine ? mine?.finished : book.finished) ?? false
    }

    private func mark(_ done: Bool) async {
        progress = done ? 1 : 0; finished = done
        await model.mark(book, done: done)
    }
}
