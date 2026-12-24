import LeerCore
import SwiftUI
import UniformTypeIdentifiers

/// What lives only on this device, into a file and back.
struct BackupView: View {
    @EnvironmentObject private var model: AppModel
    @State private var file: URL?
    @State private var problem = ""
    @State private var answer = ""
    @State private var failed = false
    @State private var choosing = false
    @State private var busy = false

    var body: some View {
        PageForm {
            Section {
                if let file { ShareLink(item: file) { Label(tr("Guardar una copia"), systemImage: "square.and.arrow.up") } }
                else if problem.isEmpty { Text(tr("Preparando la copia…")).foregroundStyle(Color.quiet) }
                else { Text(problem).foregroundStyle(Color.quiet); Button(tr("Reintentar")) { Task { await prepare() } } }
            } header: { Text(tr("Copia")) } footer: {
                Text(tr("Lleva lo que es solo tuyo: tus listas, «me gusta», estrellas y opiniones, palabras, Quiero leer, el reto de cada año, sugerencias que quitaste y los minutos leídos cada día.\n\nNo lleva tu contraseña ni tu sesión. Tampoco los libros descargados, ni el progreso y los subrayados: esos ya están en el servidor."))
            }
            Section {
                Button { choosing = true } label: { Label(busy ? tr("Recuperando…") : tr("Recuperar una copia"), systemImage: "arrow.down.doc") }.disabled(busy)
                if failed { Wrong(text: answer) } else if !answer.isEmpty { Label(answer, systemImage: "checkmark").font(.subheadline).foregroundStyle(Color.quiet).transition(.opacity) }
            } footer: { Text(tr("Añade lo que haya en la copia a lo que ya tienes. No borra nada.")) }
        }
        .settles(on: file).settles(on: answer)
        .navigationTitle(tr("Copia de seguridad")).navigationBarTitleDisplayMode(.inline)
        .task { await prepare() }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [UTType.json, UTType.data]) { result in
            switch result {
            case .success(let url): Task { await restore(url) }
            case .failure: failed = true; answer = tr("No se ha podido abrir ese archivo.")
            }
        }
    }

    private func prepare() async {
        guard model.store != nil else { return }
        problem = ""
        do {
            guard let data = try await model.backup() else { return }
            let to = FileManager.default.temporaryDirectory.appendingPathComponent(tr("Copia de Solapa \(Day.today()).json"))
            try data.write(to: to, options: .atomic)
            file = to
        } catch { file = nil; problem = (error as? BackupError)?.localizedDescription ?? tr("No se ha podido preparar la copia.") }
    }
    private func restore(_ url: URL) async {
        busy = true; answer = ""; failed = false
        defer { busy = false }
        let allowed = url.startAccessingSecurityScopedResource()
        defer { if allowed { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size < 50_000_000 else { failed = true; answer = tr("Ese archivo no es una copia de Solapa."); return }
            let n = try await model.restore(try Data(contentsOf: url))
            answer = n == 0 ? tr("Ya tenías todo lo que hay en esa copia.") : n == 1 ? tr("Recuperado: 1 cosa nueva.") : tr("Recuperado: \(n) cosas nuevas.")
            Haptic.done()
            await prepare()
        } catch { failed = true; answer = (error as? BackupError)?.localizedDescription ?? tr("No se ha podido leer ese archivo.") }
    }
}
