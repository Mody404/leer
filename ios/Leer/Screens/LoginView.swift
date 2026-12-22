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
    private enum Field { case server, username, password, shownPassword }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Leer").font(.title(size: 44))
                Text("Tu biblioteca, para seguir donde lo dejaste.").foregroundStyle(Color.quiet).padding(.bottom, 12)
                if model.expired { Text("Tu sesión ha caducado. Vuelve a entrar: lo que has leído y descargado sigue aquí.").font(.subheadline).card() }
                field("Servidor") {
                    TextField("libros.ejemplo.com", text: $server).keyboardType(.URL).textContentType(.URL).focused($focus, equals: .server)
                        .submitLabel(.next).onSubmit { focus = .username }.accessibilityLabel("Servidor")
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
                if !problem.isEmpty { Text(problem).font(.subheadline).foregroundStyle(.red) }
                Button(action: enter) { Group { if busy { ProgressView().tint(Color.onInk) } else { Text("Entrar") } }.frame(maxWidth: .infinity) }
                    .buttonStyle(Filled()).disabled(busy || server.isEmpty || username.isEmpty || password.isEmpty).padding(.top, 8)
            }
            .textInputAutocapitalization(.never).autocorrectionDisabled()
            .frame(maxWidth: 420).padding(24).padding(.top, 60).frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color.page)
        .onAppear { if server.isEmpty { server = model.lastServer } }
    }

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
                try await model.signIn(server: server, username: username.trimmingCharacters(in: .whitespaces), password: password)
            } catch ServerError.invalid {
                problem = "Esa dirección no es válida. Escríbela así: libros.ejemplo.com"
            } catch ServerError.noServer {
                problem = "No se encuentra un servidor de Leer en esa dirección. Compruébala, y que tengas conexión."
            } catch let e as APIError {
                problem = e.status == 401 && password != password.trimmingCharacters(in: .whitespaces)
                    ? "Usuario o contraseña incorrectos. La contraseña tiene un espacio al principio o al final." : e.message
            } catch { problem = "Sin conexión. Comprueba la red e inténtalo de nuevo." }
        }
    }
}
