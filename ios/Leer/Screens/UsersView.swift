import LeerCore
import SwiftUI

/// Who can come in.
struct UsersView: View {
    @EnvironmentObject private var model: AppModel
    @State private var users: [AdminUser] = []
    @State private var problem = ""
    @State private var creating = false
    @State private var resetting: AdminUser?
    @State private var deleting: AdminUser?
    @State private var name = ""
    @State private var password = ""
    @State private var admin = false

    var body: some View {
        List {
            if !problem.isEmpty { Text(problem).foregroundStyle(.red); Button(tr("Reintentar")) { problem = ""; Task { await load() } } }
            Section { NavigationLink { InviteView() } label: { Label(tr("Invitar con un código"), systemImage: "qrcode") } } footer: { Text(tr("Quien lo escanee elige su nombre y su contraseña.")) }
            Section(tr("Usuarios")) {
                ForEach(users) { u in
                    Menu {
                        Button(tr("Nueva contraseña")) { password = ""; resetting = u }
                        if u.id != model.user?.id {
                            Button(u.active ? tr("Desactivar") : tr("Activar")) { act { try await $0.updateUser(u.id, .init(active: !u.active)) } }
                            Button(u.role == .admin ? tr("Quitar administración") : tr("Hacer administrador")) { act { try await $0.updateUser(u.id, .init(role: u.role == .admin ? .user : .admin)) } }
                            Button(tr("Borrar"), role: .destructive) { deleting = u }
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(u.username).foregroundStyle(u.active ? Color.ink : .quiet)
                                Text([u.role == .admin ? tr("Administrador") : nil, u.active ? nil : tr("Desactivado"), tr("\(u.finishedCount) terminados")].compactMap { $0 }.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet)
                            }
                            Spacer()
                            Image(systemName: "ellipsis").foregroundStyle(Color.quiet)
                        }
                    }
                }
                Button(tr("Añadir usuario")) { name = ""; password = ""; admin = false; creating = true }
            }
        }
        .navigationTitle(tr("Usuarios"))
        .task { await load() }
        .sheet(isPresented: $creating) {
            NavigationStack {
                Form {
                    TextField(tr("Nombre"), text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField(tr("Contraseña (8 o más caracteres)"), text: $password).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Toggle(tr("Administrador"), isOn: $admin)
                }
                .navigationTitle(tr("Usuario nuevo")).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { creating = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(tr("Crear")) { creating = false; act { try await $0.createUser(username: name, password: password, role: admin ? .admin : .user) } }.disabled(name.count < 3 || password.count < 8)
                    }
                }
            }.presentationDetents([.medium])
        }
        .alert(tr("Nueva contraseña para \(resetting?.username ?? "")"), isPresented: Binding(get: { resetting != nil }, set: { if !$0 { resetting = nil } }), presenting: resetting) { u in
            TextField(tr("8 o más caracteres"), text: $password).textInputAutocapitalization(.never)
            Button(tr("Cambiar")) { act { try await $0.updateUser(u.id, .init(password: password)) } }
            Button(tr("Cancelar"), role: .cancel) {}
        }
        .confirmationDialog(tr("¿Borrar a \(deleting?.username ?? "")?"), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { u in
            Button(tr("Borrar"), role: .destructive) { act { try await $0.deleteUser(u.id) } }
        } message: { _ in Text(tr("Se borra también todo su progreso y sus notas.")) }
    }

    private func act(_ work: @escaping (API) async throws -> Void) {
        Task { do { if let api = model.api { try await work(api) }; problem = "" } catch { problem = model.message(error) }; await load() }
    }
    private func load() async { do { users = try await model.api?.users() ?? [] } catch { problem = model.message(error) } }
}
