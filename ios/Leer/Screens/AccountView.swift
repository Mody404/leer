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
                    NavigationLink { LinkDeviceView() } label: { Label("Vincular otro dispositivo", systemImage: "qrcode") }
                    NavigationLink { PasswordView() } label: { Label("Cambiar la contraseña", systemImage: "key") }
                    if model.user?.role == .admin { NavigationLink { AdminView() } label: { Label("Administración", systemImage: "slider.horizontal.3") } }
                }
                Section {
                    NavigationLink { AppearanceView() } label: { Label("Aspecto de la app", systemImage: "paintpalette") }
                    NavigationLink { NoticesView() } label: { Label("Avisos", systemImage: "bell") }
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
            .destinations()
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
