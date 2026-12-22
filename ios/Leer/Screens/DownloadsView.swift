import LeerCore
import SwiftUI

struct DownloadsView: View {
    @EnvironmentObject private var downloads: Downloads

    var body: some View {
        List {
            Section {
                ForEach(downloads.items) { item in
                    NavigationLink(value: item.book) {
                        HStack(spacing: 14) {
                            Cover(book: item.book, width: 42)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.book.title).font(.callout.weight(.medium)).lineLimit(2)
                                Text(item.book.authors.joined(separator: ", ")).font(.footnote).foregroundStyle(Color.quiet).lineLimit(1)
                                Text(Format.size(item.bytes)).font(.caption).foregroundStyle(Color.quiet)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .onDelete { for i in $0.map({ downloads.items[$0].id }) { downloads.remove(i) } }
            } footer: {
                if !downloads.items.isEmpty { Text("\(Format.size(downloads.items.reduce(0) { $0 + $1.bytes })) en total. Desliza un libro para quitarlo.") }
            }
            .listRowBackground(Color.surface)
        }
        .scrollContentBackground(.hidden).background(Color.page)
        .overlay { if downloads.items.isEmpty { Blank(icon: "arrow.down.circle", title: "Aún no has descargado ningún libro", text: "Descarga un libro desde su ficha para leerlo sin conexión.") } }
        .navigationTitle("Descargas")
    }
}
