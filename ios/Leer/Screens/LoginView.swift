import LeerCore
import SwiftUI

struct LoginView: View {
    @EnvironmentObject private var model: AppModel
    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var shown = false
    @State private var problem = ""
    @State private var busy = false
    @FocusState private var focus: Field?
    /// Whether there is a server where it says. nil while it is not known.
    @State private var there: Bool?
    @State private var why: ServerError?
    @State private var looking = false
    @State private var joining = false
    /// The server is known from the last time, and is not asked for again.
    @State private var settled = false
    private struct Known: Codable, Hashable, Identifiable { var server: String; var username: String; var id: String { server + "|" + username } }
    @State private var before: [Known] = []
    private static let beforeKey = "cuentas-anteriores"
    private enum Field { case server, username, password, shownPassword }

    var body: some View {
        GeometryReader { room in
            // On an iPad lying down the welcome goes at one side, and in any other place it is in the middle and not at the top.
            let across = room.size.width > 900
            let layout: AnyLayout = across ? AnyLayout(HStackLayout(alignment: .center, spacing: 64)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 28))
            ScrollView {
                layout {
                    welcome.frame(maxWidth: 420)
                    form.frame(maxWidth: 420)
                }
                .padding(24).frame(maxWidth: .infinity, minHeight: room.size.height)
            }
        }
        .settles(on: problem).settles(on: there).settles(on: settled)
        .scrollDismissesKeyboard(.interactively)
        .background(Color.page)
        .onAppear {
            before = UserDefaults.standard.data(forKey: Self.beforeKey).flatMap { try? JSONDecoder().decode([Known].self, from: $0) } ?? []
            guard server.isEmpty else { return }
            server = model.lastServer
            settled = !server.isEmpty
            if let k = before.first, k.server == server { username = k.username; focus = .password }
        }
        .task(id: server) { await look() }
        .sheet(isPresented: $joining) { JoinView(server: server, given: model.pairing) { name in let k = Known(server: model.lastServer, username: name); keep([k] + before.filter { $0 != k }) }.environmentObject(model).tint(Color.ink) }
        .onAppear { if model.pairing != nil { joining = true } }
        .onChange(of: model.pairing) { p in if p != nil { joining = true } }
        .onChange(of: joining) { on in if !on { model.pairing = nil } }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 8) {
            Fan().padding(.bottom, 16)
            Text(before.isEmpty ? tr("Bienvenido a Ratona") : tr("Hola de nuevo")).font(.title(.largeTitle)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(tr("Tu biblioteca, para seguir donde lo dejaste.")).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }
    private var form: some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.expired { Text(tr("Tu sesión ha caducado. Vuelve a entrar: lo que has leído y descargado sigue aquí.")).font(.subheadline).card() }
            if before.count > 1 || (before.count == 1 && before.first?.username != username) { accounts }
            place
            field(tr("Usuario")) {
                TextField("", text: $username).textContentType(.username).focused($focus, equals: .username)
                    .submitLabel(.next).onSubmit { focus = shown ? .shownPassword : .password }.accessibilityLabel(tr("Usuario"))
            }
            field(tr("Contraseña")) { secret }
            if !problem.isEmpty { Wrong(text: problem) }
            VStack(spacing: 10) {
                Act(text: tr("Entrar"), wide: true, state: busy ? .going : .nothing, action: enter)
                    .disabled(!busy && (server.isEmpty || username.isEmpty || password.isEmpty))
                Button { joining = true } label: { Label(tr("Entrar con un código"), systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity) }.buttonStyle(.second)
            }
            .padding(.top, 8)
            Text(tr("¿No tienes cuenta o has olvidado la contraseña? La persona que lleva el servidor puede crearla o cambiarla.")).font(.footnote).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.ink)
        .textInputAutocapitalization(.never).autocorrectionDisabled()
    }
    @ViewBuilder private var place: some View {
        if settled {
            HStack(spacing: 10) {
                light
                Text(server).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Button(tr("Cambiar")) { settled = false; focus = .server }.buttonStyle(.quiet).accessibilityLabel(tr("Cambiar de servidor"))
            }
        } else {
            field(tr("Servidor")) {
                HStack {
                    TextField("libros.ejemplo.com", text: $server).keyboardType(.URL).textContentType(.URL).focused($focus, equals: .server)
                        .submitLabel(.next).onSubmit { focus = .username }.accessibilityLabel(tr("Servidor"))
                    light
                }
            }
            if there == false, let why { Text(why == .noServer ? tr("Aún no se encuentra un servidor de Ratona ahí. Pide la dirección a quien te invitó.") : why.text).font(.footnote).foregroundStyle(Color.quiet).fixedSize(horizontal: false, vertical: true).transition(.opacity) }
        }
    }
    private var secret: some View {
        HStack {
            Group {
                if shown { TextField("", text: $password).focused($focus, equals: .shownPassword) } else { SecureField("", text: $password).focused($focus, equals: .password) }
            }
            .textContentType(.password).submitLabel(.go).onSubmit(enter).accessibilityLabel(tr("Contraseña"))
            Button { shown.toggle(); focus = shown ? .shownPassword : .password } label: { Image(systemName: shown ? "eye.slash" : "eye").morphs() }
                .buttonStyle(.icon).padding(.trailing, -10)
                .accessibilityLabel(shown ? tr("Ocultar la contraseña") : tr("Ver la contraseña"))
        }
    }

    /// Whether the server is there, told while it is being written.
    @ViewBuilder private var light: some View {
        if looking { ProgressView().controlSize(.small) }
        else if there == true { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.leaf).transition(.opacity).accessibilityLabel(tr("Servidor encontrado")) }
    }
    private func look() async {
        there = nil; looking = false
        let typed = server.trimmingCharacters(in: .whitespaces)
        guard typed.contains(".") || typed.contains(":") else { return }
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled, let url = try? Server.normalize(typed) else { return }
        looking = true
        var wrong: ServerError?
        do { try await API(server: url, token: nil).check() } catch { wrong = error as? ServerError ?? .noServer }
        guard !Task.isCancelled else { return }
        looking = false; why = wrong; there = wrong == nil
    }

    private var accounts: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Cuentas de este dispositivo")).font(.footnote.weight(.medium)).foregroundStyle(Color.quiet)
            ForEach(before) { k in
                Button { server = k.server; username = k.username; password = ""; settled = true; focus = shown ? .shownPassword : .password } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle").font(.title2).foregroundStyle(Color.leaf).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) { Text(k.username).font(.callout.weight(.medium)).foregroundStyle(Color.ink); Text(k.server).font(.caption).foregroundStyle(Color.quiet).lineLimit(1).truncationMode(.middle) }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 54).background(Color.surface, in: RoundedRectangle(cornerRadius: min(14, Appearance.shared.corners.block))).contentShape(Rectangle())
                }
                .buttonStyle(Pressed()).contextMenu { Button(role: .destructive) { keep(before.filter { $0 != k }) } label: { Label(tr("Olvidar esta cuenta"), systemImage: "trash") } }
            }
        }
    }
    /// Never the password.
    private func keep(_ list: [Known]) { before = Array(list.prefix(4)); UserDefaults.standard.set(try? JSONEncoder().encode(before), forKey: Self.beforeKey) }

    private func field(_ label: String, @ViewBuilder _ input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.footnote.weight(.medium)).foregroundStyle(Color.quiet).accessibilityHidden(true)
            input().padding(.horizontal, 14).frame(minHeight: 50).background(Color.surface, in: RoundedRectangle(cornerRadius: min(14, Appearance.shared.corners.block)))
        }
    }

    private func enter() {
        guard !busy, !server.isEmpty, !username.isEmpty, !password.isEmpty else { return }
        busy = true; problem = ""
        Task {
            defer { busy = false }
            do {
                let name = username.trimmingCharacters(in: .whitespaces)
                try await model.signIn(server: server, username: name, password: password)
                let k = Known(server: model.lastServer, username: name)
                keep([k] + before.filter { $0 != k })
            } catch let e as ServerError {
                if e != .offline { settled = false }
                problem = e.text
            } catch let e as APIError {
                problem = e.status == 401 && password != password.trimmingCharacters(in: .whitespaces)
                    ? tr("Usuario o contraseña incorrectos. La contraseña tiene un espacio al principio o al final.") : e.message
            } catch { problem = tr("Sin conexión. Comprueba la red e inténtalo de nuevo.") }
        }
    }
}
