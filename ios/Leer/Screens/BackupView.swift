import LeerCore
import SwiftUI
import UniformTypeIdentifiers

/// What lives only on this device, into a file and back.
struct BackupView: View {
    @EnvironmentObject private var model: AppModel
    @State private var file: URL?
    @State private var problem = ""
    @State private var answer = ""
    @State private var choosing = false
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                if let file { ShareLink(item: file) { Label("Guardar una copia", systemImage: "square.and.arrow.up") } }
                else if problem.isEmpty { Text("Preparando la copia…").foregroundStyle(Color.quiet) }
                else { Text(problem).foregroundStyle(Color.quiet); Button("Reintentar") { Task { await prepare() } } }
            } header: { Text("Copia") } footer: {
                Text("Lleva lo que solo está en este dispositivo: tus listas, «me gusta», estrellas y opiniones, palabras, Quiero leer, el reto de cada año, sugerencias que quitaste y los minutos leídos cada día.\n\nNo lleva tu contraseña ni tu sesión. Tampoco los libros descargados, ni el progreso y los subrayados: esos ya están en el servidor.")
            }
            Section {
                Button { choosing = true } label: { Label(busy ? "Recuperando…" : "Recuperar una copia", systemImage: "arrow.down.doc") }.disabled(busy)
                if !answer.isEmpty { Text(answer).font(.subheadline) }
            } footer: { Text("Añade lo que haya en la copia a lo que ya tienes. No borra nada.") }
        }
        .navigationTitle("Copia de seguridad").navigationBarTitleDisplayMode(.inline)
        .task { await prepare() }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [UTType.json, UTType.data]) { result in
            switch result {
            case .success(let url): Task { await restore(url) }
            case .failure: answer = "No se ha podido abrir ese archivo."
            }
        }
    }

    private func prepare() async {
        guard model.store != nil else { return }
        problem = ""
        do {
            guard let data = try await model.backup() else { return }
            let to = FileManager.default.temporaryDirectory.appendingPathComponent("Copia de Leer \(Day.today()).json")
            try data.write(to: to, options: .atomic)
            file = to
        } catch { file = nil; problem = (error as? BackupError)?.localizedDescription ?? "No se ha podido preparar la copia." }
    }
    private func restore(_ url: URL) async {
        busy = true; answer = ""
        defer { busy = false }
        let allowed = url.startAccessingSecurityScopedResource()
        defer { if allowed { url.stopAccessingSecurityScopedResource() } }
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size < 50_000_000 else { answer = "Ese archivo no es una copia de Leer."; return }
            let n = try await model.restore(try Data(contentsOf: url))
            answer = n == 0 ? "Ya tenías todo lo que hay en esa copia." : n == 1 ? "Recuperado: 1 cosa nueva." : "Recuperado: \(n) cosas nuevas."
            Haptic.done()
            await prepare()
        } catch { answer = (error as? BackupError)?.localizedDescription ?? "No se ha podido leer ese archivo." }
    }
}
