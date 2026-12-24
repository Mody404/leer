import CoreImage.CIFilterBuiltins
import LeerCore
import SwiftUI
import VisionKit

/// A code as a picture, to be read by a camera.
struct CodePicture: View {
    let text: String
    var body: some View {
        if let i = Self.draw(text) {
            Image(uiImage: i).interpolation(.none).resizable().scaledToFit().frame(width: 220, height: 220)
                .padding(16).background(.white, in: RoundedRectangle(cornerRadius: 18)).accessibilityLabel(tr("Código QR"))
        }
    }
    static func draw(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8); f.correctionLevel = "M"
        guard let o = f.outputImage, let c = CIContext().createCGImage(o, from: o.extent) else { return nil }
        return UIImage(cgImage: c)
    }
}

/// A code with how long it still lasts, made again when it is of no more use.
private struct CodeCard: View {
    let make: (API) async throws -> Code
    let steps: [String]
    var share: String?
    @EnvironmentObject private var model: AppModel
    @State private var code: Code?
    @State private var problem = ""
    private var pairing: Pairing? { code.map { Pairing(server: model.lastServer, code: $0.code) } }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let code, let pairing {
                    CodePicture(text: pairing.url.absoluteString).transition(.scale(scale: 0.92).combined(with: .opacity))
                    Text(code.code).font(.system(size: 34, weight: .semibold, design: .monospaced)).foregroundStyle(Color.ink).textSelection(.enabled)
                        .accessibilityLabel(code.code.map(String.init).joined(separator: " "))
                    TimelineView(.periodic(from: .now, by: 1)) { t in
                        // By the clock of the server: with this one ahead, a new code looked already out of date.
                        let left = Int(code.expiresAt / 1000 - t.date.timeIntervalSince1970 - Double(model.api?.clockOffset ?? 0) / 1000)
                        if left <= 0 { Button(tr("Ha caducado. Crear otro")) { Task { await load() } }.buttonStyle(.main) }
                        else { Text(left > 86_400 ? tr("Vale 7 días y una sola vez") : tr("Caduca en \(left / 60):\(String(format: "%02d", left % 60))")).font(.footnote.monospacedDigit()).foregroundStyle(Color.quiet) }
                    }
                    if let share { ShareLink(item: tr("\(share)\n\(pairing.url.absoluteString)\n\nServidor: \(pairing.server)\nCódigo: \(code.code)")) { Label(tr("Enviar la invitación"), systemImage: "square.and.arrow.up") }.buttonStyle(.main) }
                } else if !problem.isEmpty { Trouble(text: problem) { await load() } } else { ProgressView().frame(height: 252) }
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                        HStack(alignment: .firstTextBaseline, spacing: 12) { Text("\(i + 1).").font(.callout.weight(.semibold).monospacedDigit()).foregroundStyle(Color.leaf); Text(s).font(.callout).foregroundStyle(Color.ink) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).card()
            }
            .frame(maxWidth: 440).padding(24).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .settles(on: code)
        .task { if code == nil { await load() } }
    }
    private func load() async {
        code = nil; problem = ""
        do { if let api = model.api { code = try await make(api) } } catch { problem = (error as? APIError)?.status == 404 ? tr("Tu servidor aún no lo admite.") : model.message(error) }
    }
}

struct LinkDeviceView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var others = 0
    @State private var closing = false
    var body: some View {
        CodeCard(make: { try await $0.myCode() }, steps: [tr("Abre Solapa en el otro dispositivo."), tr("Toca «Entrar con un código»."), tr("Escanea este código, o escríbelo. Entrarás con tu cuenta.")])
            .safeAreaInset(edge: .bottom) {
                if others > 0 { Button(others == 1 ? tr("Cerrar la sesión en el otro dispositivo") : tr("Cerrar la sesión en los otros \(others) dispositivos")) { closing = true }.buttonStyle(.quiet).padding(.vertical, 6).padding(.horizontal, 20).frame(maxWidth: .infinity).background(Color.page) }
            }
            .navigationTitle(tr("Vincular un dispositivo")).navigationBarTitleDisplayMode(.inline)
            .task { await watch() }
            .confirmationDialog(tr("¿Cerrar las demás sesiones?"), isPresented: $closing, titleVisibility: .visible) {
                Button(tr("Cerrar sesiones"), role: .destructive) { Task { do { try await model.api?.closeOtherSessions(); others = 0; model.say(tr("Sesiones cerradas")) } catch { model.say(model.message(error)) } } }
            } message: { Text(tr("Habrá que volver a entrar en ellos. En este sigues dentro.")) }
    }
    /// Says so when the other one comes in: the code is of no more use, and nothing else would tell.
    private func watch() async {
        var before = try? await model.api?.otherSessions()
        others = before ?? 0
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let now = try? await model.api?.otherSessions() else { continue }
            if let b = before, now > b { Haptic.done(); model.say(tr("Dispositivo vinculado")); dismiss(); return }
            before = now; others = now
        }
    }
}
struct InviteView: View {
    var body: some View {
        CodeCard(make: { try await $0.invite() }, steps: [tr("La persona invitada instala Solapa."), tr("Escanea el código o abre el enlace que le envíes."), tr("Elige su nombre y su contraseña, y ya está dentro.")], share: tr("Te invito a mi biblioteca en Solapa. Abre este enlace en tu iPhone o iPad con la app instalada:"))
            .navigationTitle(tr("Invitar")).navigationBarTitleDisplayMode(.inline)
    }
}

/// Coming in with a code: read by the camera or written.
struct JoinView: View {
    let entered: (String) -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var server: String
    @State private var code = ""
    @State private var busy = false
    @State private var problem = ""
    /// It is an invitation, and it is good.
    @State private var invited: Pairing?
    @State private var name = ""
    @State private var password = ""
    private let given: Pairing?

    init(server: String, given: Pairing?, entered: @escaping (String) -> Void) {
        self.entered = entered; self.given = given
        _server = State(initialValue: given?.server ?? server); _code = State(initialValue: given?.code ?? "")
    }

    var body: some View {
        NavigationStack {
            PageForm {
                if let invited {
                    Section { Text(tr("Tu invitación vale. Elige cómo quieres entrar a partir de ahora.")) }
                    Section {
                        TextField(tr("Nombre de usuario"), text: $name).textContentType(.username)
                        SecureField(tr("Contraseña"), text: $password).textContentType(.newPassword)
                    } footer: { Text(tr("El nombre, de 3 o más letras o números, sin espacios. La contraseña, de 8 o más caracteres.")) }
                    Section { Button { go(invited, name.trimmingCharacters(in: .whitespaces), password) } label: { working(tr("Crear mi cuenta")) }.disabled(busy || name.count < 3 || password.count < 8) }
                } else {
                    if DataScannerViewController.isSupported, DataScannerViewController.isAvailable {
                        Section { Scanner { t in guard !busy, let p = Pairing(t) else { return }; server = p.server; code = p.code; Haptic.done(); go(p) }.frame(height: 260).listRowInsets(EdgeInsets()) } footer: { Text(tr("Apunta al código que sale en el otro dispositivo o en la invitación.")) }
                    }
                    Section(tr("O escríbelo")) {
                        TextField(tr("Servidor: libros.ejemplo.com"), text: $server).keyboardType(.URL)
                        TextField(tr("Código: K7QM-4RXD"), text: $code).font(.body.monospaced()).textInputAutocapitalization(.characters)
                        Button { go(Pairing(server: server, code: code)) } label: { working(tr("Entrar")) }.disabled(busy || server.isEmpty || !Pairing.fits(code))
                    }
                }
                if !problem.isEmpty { Wrong(text: problem) }
            }
            .settles(on: problem).settles(on: invited)
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .navigationTitle(invited == nil ? tr("Entrar con un código") : tr("Tu cuenta nueva")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } } }
        }
        .task { if let given { go(given) } }
    }
    private func working(_ text: String) -> some View { DoingLabel(text: text, state: busy ? .going : .nothing) }

    private func go(_ p: Pairing, _ user: String? = nil, _ pass: String? = nil) {
        guard !busy else { return }
        busy = true; problem = ""
        Task {
            defer { busy = false }
            do {
                if try await model.signIn(with: p, username: user, password: pass) { entered(model.user?.username ?? ""); Haptic.done(); dismiss() }
                else { invited = p }
            } catch let e as ServerError { problem = e.text }
            catch let e as APIError { problem = e.status == 404 ? tr("Ese servidor es de una versión anterior y no admite códigos. Entra con tu nombre y tu contraseña.") : e.message }
            catch { problem = tr("Sin conexión. Comprueba la red e inténtalo de nuevo.") }
        }
    }
}

private struct Scanner: UIViewControllerRepresentable {
    let read: (String) -> Void
    func makeCoordinator() -> Reader { Reader(read) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let v = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], isHighlightingEnabled: true)
        v.delegate = context.coordinator
        return v
    }
    func updateUIViewController(_ v: DataScannerViewController, context: Context) { context.coordinator.read = read; if !v.isScanning { try? v.startScanning() } }
    static func dismantleUIViewController(_ v: DataScannerViewController, coordinator: Reader) { v.stopScanning() }
    @MainActor final class Reader: NSObject, DataScannerViewControllerDelegate {
        var read: (String) -> Void
        private var last = ""
        init(_ r: @escaping (String) -> Void) { read = r }
        func dataScanner(_ s: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let b) in items { if let t = b.payloadStringValue, t != last { last = t; read(t) } }
        }
    }
}
