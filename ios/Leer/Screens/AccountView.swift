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

    @ObservedObject private var tongue = Tongue.shared

    var body: some View {
        NavigationStack {
            PageForm {
                Section {
                    who
                    NavigationLink(value: Office.link) { Label(tr("Vincular otro dispositivo"), systemImage: "qrcode") }
                    NavigationLink(value: Office.devices) { Label(tr("Dispositivos con tu cuenta"), systemImage: "ipad.and.iphone") }
                    NavigationLink(value: Office.password) { Label(tr("Cambiar la contraseña"), systemImage: "key") }
                    if model.user?.role == .admin { NavigationLink(value: Office.admin) { Label(tr("Administración"), systemImage: "slider.horizontal.3") } }
                }
                Section {
                    NavigationLink(value: Office.appearance) { Label(tr("Aspecto de la app"), systemImage: "paintpalette") }
                    NavigationLink(value: Office.tongue) { Label(tr("Idioma de la app"), systemImage: "globe") }
                    NavigationLink(value: Office.notices) { Label(tr("Avisos"), systemImage: "bell") }
                    NavigationLink(value: Office.backup) { Label(tr("Copia de seguridad"), systemImage: "arrow.down.doc") }
                }
                Section {
                    NavigationLink(value: Office.gestures) { Label(tr("Cómo se usa"), systemImage: "hand.tap") }
                    NavigationLink(value: Office.news) { Label(tr("Novedades"), systemImage: "sparkles") }
                    NavigationLink(value: Office.diagnosis) { Label(tr("Diagnóstico"), systemImage: "stethoscope") }
                }
                Section {
                    Toggle(tr("Datos de los libros en internet"), isOn: $online).toggleStyle(.soft)
                } footer: { Text(tr("Al abrir la ficha de un libro o verlo en Descubrir, busca su valoración, su resumen y su autor en Apple Books, Open Library y Wikipedia. Se les envía el título y el autor, nunca quién eres ni lo que lees.")) }
                Section {
                    Toggle(tr("Recordatorio diario"), isOn: Binding<Bool>(get: { reminder }, set: { turn($0) })).toggleStyle(.soft)
                    if reminder { DatePicker(tr("Hora"), selection: hour, displayedComponents: .hourAndMinute).transition(.opacity) }
                } footer: {
                    if refused {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(tr("Solapa no tiene permiso para enviar avisos."))
                            Button(tr("Abrir los Ajustes del dispositivo")) { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }.font(.footnote.weight(.semibold))
                        }
                    } else { Text(tr("Un aviso al día para leer un rato. Lo pone el propio dispositivo.")) }
                }
                Section {
                    Button(role: .destructive) { leaving = true; Task { await model.signOut() } } label: { DoingLabel(text: tr("Cerrar sesión"), state: leaving ? .going : .nothing, tint: .danger) }.disabled(leaving)
                } footer: { Text(tr("Tus descargas y tu progreso se quedan guardados en este dispositivo. Para usar otro servidor, cierra sesión y escribe su dirección al entrar.")) }
            }
            .settles(on: reminder).settles(on: refused)
            .destinations()
            .navigationTitle(tr("Tu cuenta")).navigationBarTitleDisplayMode(.inline)
            .toolbar { Button(tr("Listo")) { dismiss() } }
            // The wheel goes by many hours before it stops.
            .task(id: minutes) {
                guard reminder else { return }
                try? await Task.sleep(for: .milliseconds(600))
                if !Task.isCancelled { await schedule() }
            }
        }
    }

    private var who: some View {
        HStack(spacing: 14) {
            Initial(name: model.user?.username ?? "", size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.user?.username ?? "").font(.title(.title3)).foregroundStyle(Color.ink).lineLimit(1)
                Text(model.lastServer).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
            }
        }.padding(.vertical, 4).accessibilityElement(children: .combine)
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

struct PasswordView: View {
    @EnvironmentObject private var model: AppModel
    @State private var current = ""
    @State private var next = ""
    @State private var answer = ""
    @State private var state = Doing.nothing
    @State private var wrong = false

    var body: some View {
        PageForm {
            Section {
                SecureField(tr("Contraseña actual"), text: $current).textContentType(.password)
                SecureField(tr("Contraseña nueva"), text: $next).textContentType(.newPassword)
            } footer: { Text(tr("8 o más caracteres. Se cierra la sesión en tus demás dispositivos.")) }
            Section {
                Button { change() } label: { DoingLabel(text: tr("Cambiar"), state: state) }.disabled(state != .nothing || current.isEmpty || next.count < 8)
                if wrong { Wrong(text: answer) } else if !answer.isEmpty { Text(answer).font(.subheadline).foregroundStyle(Color.quiet).transition(.opacity) }
            }
        }
        .settles(on: answer)
        .navigationTitle(tr("Cambiar la contraseña")).navigationBarTitleDisplayMode(.inline)
    }

    private func change() {
        state = .going
        Task {
            do { try await model.api?.changePassword(current: current, next: next); answer = tr("Contraseña cambiada"); current = ""; next = ""; wrong = false; Haptic.done(); state = .done; try? await Task.sleep(for: .seconds(1)); state = .nothing }
            catch { state = .nothing; wrong = true; answer = (error as? APIError)?.message ?? tr("Sin conexión. Inténtalo de nuevo.") }
        }
    }
}
