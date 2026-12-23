import LeerCore
import SwiftUI

/// Past the last page: a quiet goodbye, and what could come next.
struct Ending: View {
    @ObservedObject var model: ReadingModel
    let close: () -> Void
    let open: (Book) -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        ScrollView {
            VStack(spacing: 26) {
                Cover(book: model.book, width: 132)
                VStack(spacing: 8) {
                    Text(tr("Fin")).font(.title(.largeTitle)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    Text(model.book.title).font(.title(.title3)).foregroundStyle(Color.ink)
                    if !model.book.authors.isEmpty { Text(model.book.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.quiet) }
                    if let t = model.timeSpent { Text(tr("Lo has leído en \(t)")).font(.subheadline).foregroundStyle(Color.quiet).padding(.top, 4) }
                }
                .multilineTextAlignment(.center)
                if !model.highlights.isEmpty { share }
                if let n = model.next { following(n).transition(still ? .opacity : .move(edge: .bottom).combined(with: .opacity)) }
                VStack(spacing: 4) {
                    Button(action: close) { Text(tr("Cerrar el libro")).frame(maxWidth: .infinity) }.buttonStyle(Filled(secondary: model.next != nil))
                    Button(tr("Volver a la última página")) { model.ending = false }.buttonStyle(.quiet)
                }
            }
            // What to read next arrives a little later.
            .animation(still ? .easeOut(duration: 0.2) : Motion.place, value: model.next?.book.id)
            .frame(maxWidth: 440).padding(.horizontal, 24).padding(.vertical, width == .regular ? 96 : 48).frame(maxWidth: .infinity)
        }
        .background(Color.page.ignoresSafeArea())
        .accessibilityAddTraits(.isModal)
    }

    private var share: some View {
        let n: Int = model.highlights.count
        let text: String = Format.markdown(title: model.book.title, authors: model.book.authors, marks: model.ordered.highlights)
        return ShareLink(item: text) { Label(n == 1 ? tr("Compartir tu subrayado") : tr("Compartir tus \(n) subrayados"), systemImage: "square.and.arrow.up").frame(maxWidth: .infinity) }.buttonStyle(.second)
    }

    private func following(_ s: Suggestion) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(s.reason).font(.footnote).foregroundStyle(Color.quiet)
            HStack(spacing: 16) {
                Cover(book: s.book, width: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.book.title).font(.headline).foregroundStyle(Color.ink).lineLimit(3)
                    if let a = s.book.authors.first { Text(a).font(.subheadline).foregroundStyle(Color.quiet).lineLimit(1) }
                }
            }
            Button { open(s.book) } label: { Label(tr("Empezar a leerlo"), systemImage: "book.fill").frame(maxWidth: .infinity) }.buttonStyle(Filled())
        }
        .card()
    }
}
