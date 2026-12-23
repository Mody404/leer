import LeerCore
import SwiftUI
import UIKit

/// Where the account is open. Each device says what it is, and nothing else.
struct DevicesView: View {
    @EnvironmentObject private var model: AppModel
    @State private var all: [Device] = []
    @State private var ready = false
    @State private var old = false
    @State private var problem = ""
    @State private var closing: Device?
    @State private var closingAll = false
    private var others: [Device] { all.filter { !$0.current } }

    var body: some View {
        PageList {
            if !problem.isEmpty { Trouble(text: problem) { await load() } }
            if old { Text(tr("Tu servidor aún no lo admite.")).foregroundStyle(Color.quiet) }
            if !ready, problem.isEmpty { ProgressView().frame(maxWidth: .infinity) }
            if let me = all.first(where: \.current) { Section(tr("Este dispositivo")) { row(me) } }
            if !others.isEmpty {
                Section { ForEach(others) { row($0) } } header: { Text(tr("Los demás")) } footer: { Text(tr("Si no reconoces alguno, ciérralo y cambia la contraseña.")) }
                if others.count > 1 { Section { Button(tr("Cerrar todas las demás"), role: .destructive) { closingAll = true } } }
            }
            if ready { Section { NavigationLink(value: Office.link) { Label(tr("Vincular otro dispositivo"), systemImage: "qrcode") } } }
        }
        .settles(on: all)
        .navigationTitle(tr("Dispositivos con tu cuenta")).navigationBarTitleDisplayMode(.inline)
        .task { await load() }.refreshable { await load() }
        .confirmationDialog(tr("¿Cerrar la sesión ahí?"), isPresented: Binding<Bool>(get: { closing != nil }, set: { if !$0 { closing = nil } }), titleVisibility: .visible, presenting: closing) { d in
            Button(tr("Cerrar sesión"), role: .destructive) { act { try await $0.close(d) } }
        } message: { _ in Text(tr("Habrá que volver a entrar en ese dispositivo. Lo que tuviera sin enviar se queda en él.")) }
        .background { Color.clear.confirmationDialog(tr("¿Cerrar las demás sesiones?"), isPresented: $closingAll, titleVisibility: .visible) {
            Button(tr("Cerrar sesiones"), role: .destructive) { act { try await $0.closeOtherSessions() } }
        } message: { Text(tr("Habrá que volver a entrar en ellos. En este sigues dentro.")) } }
    }
    private func row(_ d: Device) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon(d)).font(.title3).foregroundStyle(Color.leaf).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(d.device ?? tr("Otro dispositivo")).font(.callout.weight(.medium)).foregroundStyle(Color.ink)
                Text(d.usedAt.map { tr("Último uso: \(Format.lately($0))") } ?? tr("Abierta el \(Format.lately(d.createdAt))")).font(.footnote).foregroundStyle(Color.quiet)
            }
            Spacer(minLength: 0)
            if !d.current { Button(tr("Cerrar")) { closing = d }.font(.footnote.weight(.semibold)).buttonStyle(.borderless).frame(minHeight: 44).accessibilityLabel(tr("Cerrar la sesión en \(d.device ?? tr("Otro dispositivo"))")) }
        }
    }
    private func icon(_ d: Device) -> String { let n = d.device ?? ""; return n.hasPrefix("iPad") ? "ipad" : n.hasPrefix("iPhone") ? "iphone" : "ipad.and.iphone" }
    private func act(_ work: @escaping (API) async throws -> Void) {
        Task { do { if let api = model.api { try await work(api) }; Haptic.done(); model.say(tr("Sesión cerrada")) } catch { model.say(model.message(error)) }; await load() }
    }
    private func load() async {
        do { all = try await model.api?.devices() ?? []; problem = ""; old = false; ready = true } catch let e as APIError where e.status == 404 { old = true; ready = true } catch { if !Task.isCancelled { problem = model.message(error) } }
    }
}

/// How everything is, for when something fails and someone else has to help.
struct DiagnosisView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var downloads: Downloads
    @State private var connection: [Diagnosis.Line] = []
    @State private var device: [Diagnosis.Line] = []
    @State private var waiting = Pending()
    @State private var checking = false
    @State private var sending = Doing.nothing
    @State private var copied = Doing.nothing

    var body: some View {
        PageForm {
            Section(tr("Conexión")) {
                ForEach(connection) { line($0) }
                Button { Task { await check() } } label: { HStack { Text(tr("Volver a comprobar")); Spacer(); if checking { ProgressView() } } }.disabled(checking)
            }
            Section {
                ForEach(pending) { line($0) }
                if !waiting.isEmpty { Button { send() } label: { DoingLabel(text: tr("Enviar ahora"), state: sending) }.disabled(sending != .nothing) }
            } header: { Text(tr("Por enviar al servidor")) } footer: { Text(waiting.locked ? tr("Ahora mismo no se pueden leer tus datos. Desbloquea el dispositivo e inténtalo de nuevo.") : tr("Se envía solo en cuanto hay conexión. Mientras, está guardado en este dispositivo.")) }
            Section(tr("Este dispositivo")) { ForEach(device) { line($0) } }
            Section {
                Button { copy() } label: { DoingLabel(text: tr("Copiar el diagnóstico"), state: copied) }.disabled(checking)
            } footer: { Text(tr("Para enviárselo a quien te ayude. No lleva tu nombre, tu contraseña, tu sesión ni la dirección del servidor.")) }
        }
        .settles(on: connection).settles(on: waiting)
        .navigationTitle(tr("Diagnóstico")).navigationBarTitleDisplayMode(.inline)
        .task { await look(); await check() }
    }
    private func line(_ l: Diagnosis.Line) -> some View { LabeledContent(l.name) { Text(l.value).multilineTextAlignment(.trailing).textSelection(.enabled) }.accessibilityElement(children: .combine) }

    private var pending: [Diagnosis.Line] {
        if waiting.isEmpty { return [.init(tr("Pendiente"), waiting.locked ? tr("No se sabe") : tr("Nada"))] }
        var out: [Diagnosis.Line] = []
        if waiting.places > 0 { out.append(.init(tr("Libros con progreso nuevo"), "\(waiting.places)")) }
        if waiting.marks > 0 { out.append(.init(tr("Marcas y subrayados"), "\(waiting.marks)")) }
        if waiting.minutes > 0 { out.append(.init(tr("Minutos leídos"), "\(waiting.minutes)")) }
        if waiting.own { out.append(.init(tr("Listas, estrellas y palabras"), tr("Sí"))) }
        return out
    }
    private func check() async {
        guard let api = model.api, !checking else { return }
        checking = true
        defer { checking = false }
        var out: [Diagnosis.Line] = []
        let start = Date()
        do { try await API(server: api.server, token: nil).check(); out.append(.init(tr("Servidor"), tr("Contesta en \(Int(Date().timeIntervalSince(start) * 1000)) ms"))) } catch {
            guard !Task.isCancelled else { return }
            connection = [.init(tr("Servidor"), (error as? ServerError)?.text ?? tr("No contesta"))]
            return
        }
        do {
            let a = try await api.about()
            out.append(.init(tr("Sesión"), tr("Abierta"))); out.append(.init(tr("Versión del servidor"), a.version))
            let off = abs(a.now - Date().timeIntervalSince1970 * 1000) / 60_000
            if off >= 2 { out.append(.init(tr("Reloj"), tr("Este dispositivo y el servidor se llevan \(Int(off)) minutos"))) }
        } catch let e as APIError where e.status == 401 && e.fromServer { out.append(.init(tr("Sesión"), tr("Caducada: vuelve a entrar"))) }
        catch let e as APIError where e.status == 404 { out.append(.init(tr("Sesión"), tr("Abierta"))); out.append(.init(tr("Versión del servidor"), tr("Anterior a la 2.1"))) }
        catch { out.append(.init(tr("Sesión"), tr("No se ha podido comprobar"))) }
        if !Task.isCancelled { connection = out }
    }
    private func look() async {
        waiting = await model.store?.pending() ?? Pending()
        let d = UIDevice.current, info = Bundle.main.infoDictionary
        let free = ((try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()))?[.systemFreeSize] as? NSNumber)?.doubleValue
        device = [.init(tr("Versión de la app"), "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"), .init(tr("Sistema"), "\(d.model), \(d.systemName) \(d.systemVersion)"),
                  .init(tr("Libros descargados"), downloads.items.isEmpty ? tr("Ninguno") : "\(downloads.items.count), \(Format.size(downloads.totalBytes))")]
        if let free { device.append(.init(tr("Espacio libre"), Format.size(free))) }
    }
    private func send() {
        sending = .going
        Task {
            await model.sync?.now(); await model.shareOwn()
            await look()
            sending = waiting.isEmpty ? .done : .nothing
            if waiting.isEmpty { Haptic.done() } else { model.say(tr("Aún queda algo por enviar. Comprueba la conexión.")) }
            try? await Task.sleep(for: .seconds(1)); sending = .nothing
        }
    }
    private func copy() {
        let server = model.api?.server
        UIPasteboard.general.string = Diagnosis(connection + pending + device).text(hiding: [model.lastServer, server?.absoluteString ?? "", server?.host ?? "", model.user?.username ?? ""])
        Haptic.done(); copied = .done
        Task { try? await Task.sleep(for: .seconds(1.2)); copied = .nothing }
    }
}
