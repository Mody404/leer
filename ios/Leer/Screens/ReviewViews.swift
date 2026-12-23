import LeerCore
import SwiftUI

/// What the others who read from the same server say of a book. Each one decides whether theirs is seen.
struct ReviewsCard: View {
    let book: Book
    @EnvironmentObject private var model: AppModel
    @State private var all: [Review] = []
    @State private var whole = false
    private var others: [Review] { all.filter { !$0.mine } }
    var body: some View {
        VStack(spacing: 0) {
            if !others.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text(tr("Lo que dicen otros lectores")).font(.headline)
                    ForEach(whole ? others : Array(others.prefix(3))) { r in ReviewRow(review: r) }
                    if others.count > 3, !whole { Button(tr("Ver las \(others.count)")) { withAnimation { whole = true } }.font(.subheadline.weight(.medium)).frame(minHeight: 36) }
                }.card()
            }
        }
        .task(id: "\(book.id)-\(model.changes)") { if let r = try? await model.api?.reviews(book.id) { all = r } }
    }
}
struct ReviewRow: View {
    let review: Review
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(review.username).font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink)
                if review.stars > 0 { SmallStars(stars: review.stars) }
                Spacer(minLength: 0)
                Text(Date(timeIntervalSince1970: review.updatedAt / 1000), format: .dateTime.day().month().year()).font(.caption).foregroundStyle(Color.quiet)
            }
            if !review.text.isEmpty { Text(review.text).font(.system(.callout, design: .serif)).foregroundStyle(Color.ink).textSelection(.enabled) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Report.Kind {
    var name: String {
        switch self {
        case .broken: return tr("No se abre o está dañado")
        case .wrong: return tr("Es otro libro")
        case .details: return tr("El título, el autor o la serie están mal")
        case .cover: return tr("La portada no es la suya")
        case .other: return tr("Otra cosa")
        }
    }
    var icon: String { switch self { case .broken: return "exclamationmark.triangle"; case .wrong: return "questionmark.folder"; case .details: return "character.cursor.ibeam"; case .cover: return "photo"; case .other: return "ellipsis.bubble" } }
}

/// Telling whoever runs the library that something is wrong with a book.
struct ReportSheet: View {
    let book: Book
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var kind: Report.Kind?
    @State private var note = ""
    @State private var sending = false
    @State private var problem = ""
    var body: some View {
        NavigationStack {
            PageForm {
                Section { BookLine(book: book) }
                Section(tr("¿Qué le pasa?")) {
                    ForEach(Report.Kind.allCases, id: \.self) { k in
                        Button { kind = k; Haptic.tap() } label: {
                            HStack { Label(k.name, systemImage: k.icon).foregroundStyle(Color.ink); Spacer(); if kind == k { Image(systemName: "checkmark").foregroundStyle(Color.leaf).transition(.opacity) } }.contentShape(Rectangle())
                        }.accessibilityAddTraits(kind == k ? .isSelected : [])
                    }
                }
                Section { TextField(tr("Explícalo, si quieres"), text: $note, axis: .vertical).lineLimit(2...6) } footer: { Text(tr("Lo verá quien lleva la biblioteca, con tu nombre. Te avisaremos cuando lo resuelva.")) }
                if !problem.isEmpty { Wrong(text: problem) }
            }
            .settles(on: kind).settles(on: problem)
            .navigationTitle(tr("Avisar de un problema")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Cancelar")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button { send() } label: { DoingLabel(text: tr("Enviar"), state: sending ? .going : .nothing) }.disabled(kind == nil || sending) }
            }
        }
    }
    private func send() {
        guard let kind else { return }
        sending = true
        Task {
            defer { sending = false }
            do { try await model.api?.report(book.id, kind, note: note); Haptic.done(); model.say(tr("Enviado. Gracias por avisar")); dismiss() }
            catch { problem = (error as? APIError)?.status == 404 ? tr("Tu servidor aún no lo admite.") : model.message(error) }
        }
    }
}
