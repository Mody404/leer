import LeerCore
import SwiftUI

/// Five stars to touch. Touching the last one lit takes them all off.
struct Stars: View {
    let stars: Int
    let choose: (Int) -> Void
    /// How many times each was touched: only the one under the finger jumps, and not when the page arrives.
    @State private var taps = [Int](repeating: 0, count: 6)
    var body: some View {
        HStack(spacing: 0) {
            ForEach(1..<6, id: \.self) { n in
                Button { taps[n] += 1; choose(n == stars ? 0 : n); Haptic.tap() } label: {
                    Image(systemName: n <= stars ? "star.fill" : "star").imageScale(.large).foregroundStyle(n <= stars ? Color.leaf : Color.quiet).morphs().springs(on: n <= stars, Motion.touch).hop(on: taps[n]).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(n == 1 ? tr("1 estrella") : tr("\(n) estrellas")).accessibilityAddTraits(n == stars ? .isSelected : [])
            }
        }
    }
}
/// The same, only to look at.
struct SmallStars: View {
    let stars: Int
    var body: some View {
        HStack(spacing: 2) { ForEach(0..<stars, id: \.self) { _ in Image(systemName: "star.fill") } }
            .font(.system(size: 9)).foregroundStyle(Color.leaf)
            .accessibilityElement(children: .ignore).accessibilityLabel(stars == 1 ? tr("1 estrella") : tr("\(stars) estrellas"))
    }
}

/// What the person thought of a book.
struct OpinionSheet: View {
    let book: Book
    var saved: (Opinion?) -> Void = { _ in }
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var stars = 0
    @State private var text = ""
    @State private var ready = false
    @State private var shared = false
    @State private var problem = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Cover(book: book, width: 84)
                    Text(book.title).font(.title(.title3)).multilineTextAlignment(.center)
                    Stars(stars: stars) { stars = $0 }
                    ThumbButtons(book: book)
                    TextField(tr("Tu opinión, si quieres"), text: $text, axis: .vertical).lineLimit(3...10)
                        .padding(14).background(Color.surface, in: RoundedRectangle(cornerRadius: min(14, Appearance.shared.corners.block)))
                    Toggle(isOn: $shared) { VStack(alignment: .leading, spacing: 2) { Text(tr("Compartirla como reseña")).font(.callout.weight(.medium)); Text(shared ? tr("La verán, con tu nombre, los demás lectores de tu servidor.") : tr("Ahora solo la ves tú.")).font(.footnote).foregroundStyle(Color.quiet) } }
                    if !problem.isEmpty { Wrong(text: problem) }
                }
                .frame(maxWidth: 480).padding(24).frame(maxWidth: .infinity)
            }
            .background(Color.page)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(tr("¿Qué te ha parecido?")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("Ahora no")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(tr("Guardar")) { save() }.disabled(!ready) }
            }
        }
        .presentationDetents([.medium, .large])
        .task {
            if let o = await model.store?.opinion(book.id) { stars = o.stars; text = o.text; shared = o.shared == true }
            ready = true
        }
    }
    private func save() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let o: Opinion? = stars == 0 && words.isEmpty ? nil : Opinion(stars: stars, text: words, shared: shared ? true : nil)
        ready = false; problem = ""
        Task { [store = model.store] in
            defer { ready = true }
            guard await model.share(o, of: book.id) else { problem = tr("Sin conexión no se puede cambiar la reseña que ven los demás. Desactiva compartir o inténtalo luego."); return }
            await store?.setOpinion(book.id, o)
            saved(o)
            model.touched(book.id)
            Haptic.done()
            dismiss()
        }
    }
}

/// On the page of a finished book.
struct OpinionCard: View {
    let book: Book
    let finished: Bool
    @EnvironmentObject private var model: AppModel
    @State private var opinion: Opinion?
    @State private var writing = false
    /// Which of the touches is the last one: with several in a row, the answer to the first may be the last to come.
    @State private var turn = 0

    var body: some View {
        // Not a Group: with nothing inside, it would never look for the opinion.
        VStack(spacing: 0) {
            if finished || opinion != nil {
                VStack(alignment: .leading, spacing: 8) {
                    Text(opinion == nil ? tr("¿Qué te ha parecido?") : tr("Tu opinión")).font(.headline)
                    Stars(stars: opinion?.stars ?? 0) { rate($0) }.padding(.leading, -10)
                    if let t = opinion?.text, !t.isEmpty { Text(t).font(.system(.callout, design: .serif)).textSelection(.enabled) }
                    Button(opinion?.text.isEmpty ?? true ? tr("Escribir unas palabras") : tr("Cambiar lo escrito")) { writing = true }.buttonStyle(.quiet)
                    Text(opinion?.shared == true ? tr("La ven los demás lectores de tu servidor.") : tr("Solo la ves tú.")).font(.caption).foregroundStyle(Color.quiet)
                }
                .card()
            }
        }
        .task(id: "\(book.id)-\(model.changes)") { opinion = await model.store?.opinion(book.id) }
        .sheet(isPresented: $writing) { OpinionSheet(book: book) { opinion = $0 }.tint(Color.ink).toggleStyle(.soft) }
    }
    private func rate(_ n: Int) {
        let text = opinion?.text ?? ""
        let o: Opinion? = n == 0 && text.isEmpty ? nil : Opinion(stars: n, text: text, shared: opinion?.shared)
        let before = opinion
        opinion = o
        turn += 1
        let mine = turn
        Task { [store = model.store] in
            guard await model.share(o, of: book.id) else { if mine == turn { opinion = before }; model.say(tr("Sin conexión no se puede cambiar una reseña compartida")); return }
            guard mine == turn else { return }
            await store?.setOpinion(book.id, o); model.touched(book.id)
        }
    }
}
