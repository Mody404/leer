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
    @State private var looking = false
    @State private var joining = false
    /// The server is known from the last time, and is not asked for again.
    @State private var settled = false
    private struct Known: Codable, Hashable, Identifiable { var server: String; var username: String; var id: String { server + "|" + username } }
    @State private var before: [Known] = []
    private static let beforeKey = "cuentas-anteriores"
    private enum Field { case server, username, password, shownPassword }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "book.closed.fill").font(.system(size: 26)).foregroundStyle(Color.onLeaf).frame(width: 64, height: 64)
                    .background(Color.leaf, in: RoundedRectangle(cornerRadius: min(18, Appearance.shared.corners.block), style: .continuous)).accessibilityHidden(true)
                Text(before.isEmpty ? "Bienvenido a Leer" : "Hola de nuevo").font(.title(size: 36)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                Text("Tu biblioteca, para seguir donde lo dejaste.").foregroundStyle(Color.quiet).padding(.bottom, 8)
                Button { joining = true } label: { Label("Entrar con un código", systemImage: "qrcode.viewfinder").frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: true))
                if model.expired { Text("Tu sesión ha caducado. Vuelve a entrar: lo que has leído y descargado sigue aquí.").font(.subheadline).card() }
                if before.count > 1 || (before.count == 1 && before.first?.username != username) { accounts }
                if settled {
                    HStack(spacing: 10) {
                        light
                        Text(server).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Button("Cambiar") { settled = false; focus = .server }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).accessibilityLabel("Cambiar de servidor")
                    }
                } else {
                    field("Servidor") {
                        HStack {
                            TextField("libros.ejemplo.com", text: $server).keyboardType(.URL).textContentType(.URL).focused($focus, equals: .server)
                                .submitLabel(.next).onSubmit { focus = .username }.accessibilityLabel("Servidor")
                            light
                        }
                    }
                    if there == false { Text("Aún no se encuentra un servidor de Leer ahí. Pide la dirección a quien te invitó.").font(.footnote).foregroundStyle(Color.quiet) }
                }
                field("Usuario") {
                    TextField("", text: $username).textContentType(.username).focused($focus, equals: .username)
                        .submitLabel(.next).onSubmit { focus = shown ? .shownPassword : .password }.accessibilityLabel("Usuario")
                }
                field("Contraseña") {
                    HStack {
                        Group {
                            if shown { TextField("", text: $password).focused($focus, equals: .shownPassword) } else { SecureField("", text: $password).focused($focus, equals: .password) }
                        }
                        .textContentType(.password).submitLabel(.go).onSubmit(enter).accessibilityLabel("Contraseña")
                        Button { shown.toggle(); focus = shown ? .shownPassword : .password } label: { Image(systemName: shown ? "eye.slash" : "eye").foregroundStyle(Color.quiet) }
                            .accessibilityLabel(shown ? "Ocultar la contraseña" : "Ver la contraseña")
                    }
                }
                if !problem.isEmpty { Label(problem, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
                Button(action: enter) { Group { if busy { ProgressView().tint(Color.onInk) } else { Text("Entrar") } }.frame(maxWidth: .infinity) }
                    .buttonStyle(Filled()).disabled(busy || server.isEmpty || username.isEmpty || password.isEmpty).padding(.top, 8)
                Text("¿No tienes cuenta o has olvidado la contraseña? La persona que lleva el servidor puede crearla o cambiarla.").font(.footnote).foregroundStyle(Color.quiet)
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .frame(maxWidth: 420).padding(24).padding(.top, 60).frame(maxWidth: .infinity)
        }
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

    /// Whether the server is there, told while it is being written.
    @ViewBuilder private var light: some View {
        if looking { ProgressView().controlSize(.small) }
        else if there == true { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.leaf).accessibilityLabel("Servidor encontrado") }
    }
    private func look() async {
        there = nil; looking = false
        let typed = server.trimmingCharacters(in: .whitespaces)
        guard typed.contains(".") || typed.contains(":") else { return }
        try? await Task.sleep(for: .milliseconds(700))
        guard !Task.isCancelled, let url = try? Server.normalize(typed) else { return }
        looking = true
        let ok = (try? await API(server: url, token: nil).check()) != nil
        guard !Task.isCancelled else { return }
        looking = false; there = ok
    }

    private var accounts: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Cuentas de este dispositivo").font(.footnote.weight(.medium)).foregroundStyle(Color.quiet)
            ForEach(before) { k in
                Button { server = k.server; username = k.username; password = ""; settled = true; focus = shown ? .shownPassword : .password } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle").font(.title2).foregroundStyle(Color.leaf).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) { Text(k.username).font(.callout.weight(.medium)).foregroundStyle(Color.ink); Text(k.server).font(.caption).foregroundStyle(Color.quiet).lineLimit(1).truncationMode(.middle) }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14).frame(minHeight: 54).background(Color.surface, in: RoundedRectangle(cornerRadius: min(14, Appearance.shared.corners.block))).contentShape(Rectangle())
                }
                .buttonStyle(.plain).contextMenu { Button(role: .destructive) { keep(before.filter { $0 != k }) } label: { Label("Olvidar esta cuenta", systemImage: "trash") } }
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
            } catch ServerError.invalid {
                problem = "Esa dirección no es válida. Escríbela así: libros.ejemplo.com"
            } catch ServerError.noServer {
                settled = false
                problem = "No se encuentra un servidor de Leer en esa dirección. Compruébala, y que tengas conexión."
            } catch let e as APIError {
                problem = e.status == 401 && password != password.trimmingCharacters(in: .whitespaces)
                    ? "Usuario o contraseña incorrectos. La contraseña tiene un espacio al principio o al final." : e.message
            } catch { problem = "Sin conexión. Comprueba la red e inténtalo de nuevo." }
        }
    }
}
