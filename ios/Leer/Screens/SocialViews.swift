import LeerCore
import SwiftUI

/// To someone else who reads from the same server.
struct RecommendSheet: View {
    let book: Book
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var people: [Person] = []
    @State private var chosen: Person?
    @State private var note = ""
    @State private var ready = false
    @State private var sending = false
    @State private var problem = ""
    var body: some View {
        NavigationStack {
            PageForm {
                Section { BookLine(book: book) }
                if ready, people.isEmpty { Text(tr("No hay nadie más en tu servidor.")).foregroundStyle(Color.quiet) }
                if !people.isEmpty {
                    Section(tr("¿A quién?")) {
                        ForEach(people) { p in
                            Button { chosen = p } label: { HStack { Text(p.username).foregroundStyle(Color.ink); Spacer(); if chosen == p { Image(systemName: "checkmark").foregroundStyle(Color.leaf) } }.contentShape(Rectangle()) }
                                .accessibilityAddTraits(chosen == p ? .isSelected : [])
                        }
                    }
                    Section { TextField(tr("Dile por qué, si quieres"), text: $note, axis: .vertical).lineLimit(1...5) }
                }
                if !problem.isEmpty { Wrong(text: problem) }
            }
            .settles(on: chosen).settles(on: people).settles(on: problem)
            .navigationTitle(tr("Recomendar")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button { send() } label: { DoingLabel(text: tr("Enviar"), state: sending ? .going : .nothing) }.disabled(chosen == nil || sending) }
            }
        }
        .presentationDetents([.medium, .large])
        .task { do { people = try await model.api?.people() ?? []; if people.count == 1 { chosen = people[0] }; ready = true } catch { problem = (error as? APIError)?.status == 404 ? tr("Tu servidor aún no lo admite.") : model.message(error) } }
    }
    private func send() {
        guard let p = chosen else { return }
        sending = true
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            defer { sending = false }
            do { try await model.api?.recommend(book.id, to: p.id, note: text.isEmpty ? nil : String(text.prefix(500))); Haptic.done(); model.say(tr("Recomendado a \(p.username)")); dismiss() } catch { problem = model.message(error) }
        }
    }
}

/// What has happened in the library since the last time.
struct NoticesView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var notifier = Notifier.shared
    @AppStorage(Notifier.onKey) private var on = false
    @State private var refused = false
    @State private var unread: Set<String> = []
    @Environment(\.openURL) private var openURL
    private static let icons: [Notice.Kind: String] = [.recommendation: "person.2", .request: "tray.and.arrow.down", .report: "checkmark.bubble", .author: "person", .series: "square.stack"]
    var body: some View {
        PageList {
            Section {
                Toggle(tr("Avisarme con la app cerrada"), isOn: Binding<Bool>(get: { on }, set: { turn($0) })).toggleStyle(.soft)
            } footer: {
                if refused { Button(tr("Ratona no tiene permiso para avisar. Abrir los Ajustes")) { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }.font(.footnote.weight(.semibold)) }
                else { Text(tr("Lo mira el propio dispositivo de vez en cuando, así que puede tardar unas horas.")) }
            }
            if notifier.box.list.isEmpty {
                // In the list and not over it: lying down or with large letters it was written over the switch.
                Section { Blank(icon: "bell", title: tr("Nada nuevo"), text: tr("Aquí verás los libros nuevos de tus autores y series, lo que te recomienden y lo que pediste.")).frame(maxWidth: .infinity) }.listRowBackground(Color.clear)
            }
            Section {
                ForEach(notifier.box.list) { n in
                    let row = HStack(alignment: .top, spacing: 14) {
                        Image(systemName: Self.icons[n.kind] ?? "bell").foregroundStyle(Color.leaf).frame(width: 26).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(n.title).font(.callout.weight(unread.contains(n.id) ? .semibold : .regular)).foregroundStyle(Color.ink)
                            Text(n.text).font(.footnote).foregroundStyle(Color.quiet)
                        }
                    }.padding(.vertical, 4)
                    Group { if let id = n.bookId { NavigationLink(value: Book(id: id, title: n.title)) { row } } else { row } }
                        .swipeActions { Button(tr("Quitar"), role: .destructive) { remove(n) } }
                }
            }
        }
        .settles(on: notifier.box.list).settles(on: refused)
        .navigationTitle(tr("Avisos"))
        .refreshable { await model.lookForNews() }
        .onAppear { unread = Set(notifier.box.list.filter { !$0.read }.map(\.id)); notifier.readAll() }
    }
    private func remove(_ n: Notice) {
        notifier.remove(n.id)
        // Put away on every device.
        if n.kind == .recommendation { Task { try? await model.api?.putAway(String(n.id.dropFirst(2))) } }
    }
    private func turn(_ yes: Bool) {
        guard yes else { on = false; return }
        Task { on = await Notifier.allow(); refused = !on; Notifier.plan() }
    }
}
