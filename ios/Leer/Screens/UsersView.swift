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
    @State private var password = ""
    @State private var ready = false
    @State private var text = ""
    private var shown: [AdminUser] { let t = text.trimmingCharacters(in: .whitespaces); return t.isEmpty ? users : users.filter { $0.username.localizedStandardContains(t) } }
    private func about(_ u: AdminUser) -> String {
        [u.role == .admin ? tr("Administrador") : nil, u.active ? nil : tr("Desactivado"), u.finishedCount == 1 ? tr("1 terminado") : tr("\(u.finishedCount) terminados")].compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { problem = ""; await load() } }
            Section { NavigationLink(value: Office.invite) { Label(tr("Invitar con un código"), systemImage: "qrcode") } } footer: { Text(tr("Quien lo escanee elige su nombre y su contraseña.")) }
            if !ready, problem.isEmpty { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
            Section(tr("Usuarios")) {
                ForEach(shown) { u in
                    Menu {
                        Section { Button { password = ""; resetting = u } label: { Label(tr("Nueva contraseña"), systemImage: "key") } }
                        if u.id != model.user?.id {
                            Section {
                                Button { act { try await $0.updateUser(u.id, .init(role: u.role == .admin ? .user : .admin)) } } label: { Label(u.role == .admin ? tr("Quitar administración") : tr("Hacer administrador"), systemImage: "slider.horizontal.3") }
                                Button { act { try await $0.updateUser(u.id, .init(active: !u.active)) } } label: { Label(u.active ? tr("Desactivar") : tr("Activar"), systemImage: u.active ? "pause.circle" : "play.circle") }
                            }
                            MenuErase(text: tr("Borrar")) { deleting = u }
                        }
                    } label: {
                        HStack(spacing: 14) {
                            Initial(name: u.username).opacity(u.active ? 1 : 0.5)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(u.username).foregroundStyle(u.active ? Color.ink : .quiet)
                                Text(about(u)).font(.footnote).foregroundStyle(Color.quiet)
                                Text(u.lastSeenAt.map { tr("Última vez: \(Format.lately($0))") } ?? tr("Aún no ha entrado")).font(.footnote).foregroundStyle(Color.quiet)
                            }
                            Spacer()
                            Image(systemName: "ellipsis").foregroundStyle(Color.quiet).accessibilityHidden(true)
                        }.multilineTextAlignment(.leading).contentShape(Rectangle())
                    }
                }
                Button { creating = true } label: { Label(tr("Añadir usuario"), systemImage: "person.badge.plus") }
            }
        }
        .settles(on: users.map(\.id))
        .searchable(text: $text, prompt: tr("Nombre")).autocorrectionDisabled()
        .navigationTitle(tr("Usuarios"))
        .task { await load() }.refreshable { await load() }
        .sheet(isPresented: $creating) {
            NewUserSheet { Task { await load() } }.environmentObject(model).tint(Color.ink).presentationDetents([.medium, .large])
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
    private func load() async { do { users = try await model.api?.users() ?? []; ready = true } catch { if !Task.isCancelled { problem = model.message(error) } } }
}

/// The first letter of a name, where there is no picture.
struct Initial: View {
    let name: String
    var size: CGFloat = 38
    var body: some View {
        Text(name.prefix(1).uppercased()).font(.title(size: size * 0.44)).foregroundStyle(Color.ink)
            .frame(width: size, height: size).background(Color.soft, in: Corners.pill).accessibilityHidden(true)
    }
}

/// It stays open until the account is made: with the name taken, only that has to be written again.
private struct NewUserSheet: View {
    let made: () -> Void
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var password = ""
    @State private var admin = false
    @State private var state = Doing.nothing
    @State private var problem = ""
    private var clean: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            PageForm {
                Section {
                    TextField(tr("Nombre"), text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField(tr("Contraseña (8 o más caracteres)"), text: $password).textInputAutocapitalization(.never).autocorrectionDisabled()
                } footer: { Text(tr("El nombre, de 3 o más letras o números, sin espacios. La contraseña, de 8 o más caracteres.")) }
                Section { Toggle(tr("Administrador"), isOn: $admin).toggleStyle(.soft) }
                if !problem.isEmpty { Wrong(text: problem) }
            }
            .settles(on: problem).disabled(state != .nothing)
            .navigationTitle(tr("Usuario nuevo")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button { create() } label: { DoingLabel(text: tr("Crear"), state: state) }.disabled(clean.count < 3 || password.count < 8 || state != .nothing) }
            }
            .interactiveDismissDisabled(state == .going)
        }
    }
    private func create() {
        guard state == .nothing, let api = model.api else { return }
        state = .going; problem = ""
        Task {
            do { try await api.createUser(username: clean, password: password, role: admin ? .admin : .user); Haptic.done(); made(); dismiss() } catch { state = .nothing; problem = model.message(error) }
        }
    }
}
