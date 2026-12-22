import LeerCore
import SwiftUI

struct AccountView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var leaving = false
    @State private var refused = false
    @AppStorage(Reminder.onKey) private var reminder = false
    @AppStorage(Reminder.minutesKey) private var minutes = Reminder.usual
    @Environment(\.openURL) private var openURL
    @AppStorage(FactsBook.key) private var online = true

    /// The hour of the reminder, as the picker wants it.
    private var hour: Binding<Date> {
        Binding<Date>(
            get: { Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date() },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                minutes = (c.hour ?? 21) * 60 + (c.minute ?? 30)
            })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Usuario", value: model.user?.username ?? "")
                    LabeledContent("Servidor", value: model.lastServer)
                    NavigationLink("Cambiar la contraseña") { PasswordView() }
                    if model.user?.role == .admin { NavigationLink("Administración") { AdminView() } }
                }
                Section {
                    NavigationLink { AppearanceView() } label: { Label("Aspecto de la app", systemImage: "paintpalette") }
                    NavigationLink { BackupView() } label: { Label("Copia de seguridad", systemImage: "arrow.down.doc") }
                    NavigationLink { GesturesView() } label: { Label("Cómo se usa", systemImage: "hand.tap") }
                    NavigationLink { NewsView() } label: { Label("Novedades", systemImage: "sparkles") }
                }
                Section {
                    Toggle("Datos de los libros en internet", isOn: $online).tint(Color.leaf)
                } footer: { Text("Al abrir la ficha de un libro o verlo en Descubrir, busca su valoración, su resumen y su autor en Apple Books, Open Library y Wikipedia. Se les envía el título y el autor, nunca quién eres ni lo que lees.") }
                Section {
                    Toggle("Recordatorio diario", isOn: Binding<Bool>(get: { reminder }, set: { turn($0) })).tint(Color.leaf)
                    if reminder { DatePicker("Hora", selection: hour, displayedComponents: .hourAndMinute) }
                } footer: {
                    if refused {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Leer no tiene permiso para enviar avisos.")
                            Button("Abrir los Ajustes del dispositivo") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }.font(.footnote.weight(.semibold))
                        }
                    } else { Text("Un aviso al día para leer un rato. Lo pone el propio dispositivo.") }
                }
                Section {
                    Button(leaving ? "Cerrando la sesión…" : "Cerrar sesión", role: .destructive) { leaving = true; Task { await model.signOut() } }.disabled(leaving)
                } footer: { Text("Tus descargas y tu progreso se quedan guardados en este dispositivo. Para usar otro servidor, cierra sesión y escribe su dirección al entrar.") }
            }
            .navigationTitle("Tu cuenta").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Listo") { dismiss() } }
            // The wheel goes by many hours before it stops.
            .task(id: minutes) {
                guard reminder else { return }
                try? await Task.sleep(for: .milliseconds(600))
                if !Task.isCancelled { await schedule() }
            }
        }
    }

    private func turn(_ on: Bool) {
        refused = false
        reminder = on
        if on { Task { await schedule() } } else { Reminder.stop() }
    }
    private func schedule() async {
        let ok = await Reminder.start(minutes: minutes)
        if !reminder { Reminder.stop() } // turned off while asking
        else if !ok { reminder = false; refused = true }
    }

}

private struct PasswordView: View {
    @EnvironmentObject private var model: AppModel
    @State private var current = ""
    @State private var next = ""
    @State private var answer = ""
    @State private var changing = false

    var body: some View {
        Form {
            Section {
                SecureField("Contraseña actual", text: $current).textContentType(.password)
                SecureField("Contraseña nueva", text: $next).textContentType(.newPassword)
            } footer: { Text("8 o más caracteres.") }
            Section {
                Button("Cambiar") { change() }.disabled(changing || current.isEmpty || next.count < 8)
                if !answer.isEmpty { Text(answer).font(.subheadline).foregroundStyle(Color.quiet) }
            }
        }
        .navigationTitle("Cambiar la contraseña").navigationBarTitleDisplayMode(.inline)
    }

    private func change() {
        changing = true
        Task {
            defer { changing = false }
            do { try await model.api?.changePassword(current: current, next: next); answer = "Contraseña cambiada"; current = ""; next = ""; Haptic.done() }
            catch { answer = (error as? APIError)?.message ?? "Sin conexión. Inténtalo de nuevo." }
        }
    }
}

struct AdminView: View {
    @EnvironmentObject private var model: AppModel
    @State private var users: [AdminUser] = []
    @State private var problem = ""
    @State private var scan = ""
    @State private var scanning = false
    @State private var creating = false
    @State private var resetting: AdminUser?
    @State private var deleting: AdminUser?
    @State private var name = ""
    @State private var password = ""
    @State private var admin = false

    var body: some View {
        List {
            if !problem.isEmpty { Text(problem).foregroundStyle(.red); Button("Reintentar") { problem = ""; Task { await load() } } }
            Section("Usuarios") {
                ForEach(users) { u in
                    Menu {
                        Button("Nueva contraseña") { password = ""; resetting = u }
                        if u.id != model.user?.id {
                            Button(u.active ? "Desactivar" : "Activar") { act { try await $0.updateUser(u.id, .init(active: !u.active)) } }
                            Button(u.role == .admin ? "Quitar administración" : "Hacer administrador") { act { try await $0.updateUser(u.id, .init(role: u.role == .admin ? .user : .admin)) } }
                            Button("Borrar", role: .destructive) { deleting = u }
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(u.username).foregroundStyle(u.active ? Color.ink : .quiet)
                                Text([u.role == .admin ? "Administrador" : nil, u.active ? nil : "Desactivado", "\(u.finishedCount) terminados"].compactMap { $0 }.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet)
                            }
                            Spacer()
                            Image(systemName: "ellipsis").foregroundStyle(Color.quiet)
                        }
                    }
                }
                Button("Añadir usuario") { name = ""; password = ""; admin = false; creating = true }
            }
            Section {
                Button(scanning ? "Buscando…" : "Buscar libros nuevos") {
                    scanning = true
                    Task {
                        defer { scanning = false }
                        do { if let r = try await model.api?.rescan() { scan = "\(r.added) nuevos, \(r.updated) cambiados, \(r.missing) que ya no están"; model.reload() } } catch { scan = model.message(error) }
                    }
                }.disabled(scanning)
            } footer: { Text(scan) }
        }
        .navigationTitle("Administración")
        .task { await load() }
        .sheet(isPresented: $creating) {
            NavigationStack {
                Form {
                    TextField("Nombre", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Contraseña (8 o más caracteres)", text: $password).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Toggle("Administrador", isOn: $admin)
                }
                .navigationTitle("Usuario nuevo").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { creating = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Crear") { creating = false; act { try await $0.createUser(username: name, password: password, role: admin ? .admin : .user) } }.disabled(name.count < 3 || password.count < 8)
                    }
                }
            }.presentationDetents([.medium])
        }
        .alert("Nueva contraseña para \(resetting?.username ?? "")", isPresented: Binding(get: { resetting != nil }, set: { if !$0 { resetting = nil } }), presenting: resetting) { u in
            TextField("8 o más caracteres", text: $password).textInputAutocapitalization(.never)
            Button("Cambiar") { act { try await $0.updateUser(u.id, .init(password: password)) } }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("¿Borrar a \(deleting?.username ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { u in
            Button("Borrar", role: .destructive) { act { try await $0.deleteUser(u.id) } }
        } message: { _ in Text("Se borra también todo su progreso y sus notas.") }
    }

    private func act(_ work: @escaping (API) async throws -> Void) {
        Task { do { if let api = model.api { try await work(api) }; problem = "" } catch { problem = model.message(error) }; await load() }
    }
    private func load() async { do { users = try await model.api?.users() ?? [] } catch { problem = model.message(error) } }
}
