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
                    if others.count > 3, !whole { Button(tr("Ver las \(others.count)")) { withAnimation(.easeOut(duration: 0.2)) { whole = true } }.buttonStyle(.quiet) }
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
