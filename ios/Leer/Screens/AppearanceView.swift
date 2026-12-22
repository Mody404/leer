import SwiftUI

/// Ready-made looks for the app, and the pieces to change one by one.
struct AppearanceView: View {
    @EnvironmentObject private var look: Appearance

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Plantillas").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 14)], spacing: 18) {
                    ForEach(Skin.all) { s in
                        let chosen = look.skin.id == s.id
                        Button { look.choose(s) } label: {
                            VStack(spacing: 8) {
                                Sketch(skin: s).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(chosen ? Color.ink : .gray.opacity(0.25), lineWidth: chosen ? 2.5 : 1))
                                Text(s.name).font(.system(.footnote, design: s.face.design).weight(chosen ? .semibold : .regular))
                            }
                        }
                        .buttonStyle(.plain).accessibilityLabel("Plantilla \(s.name)").accessibilityAddTraits(chosen ? .isSelected : [])
                    }
                }
                VStack(spacing: 16) {
                    row("Luz") { Picker("Luz", selection: $look.dark) { Text("Automática").tag(Bool?.none); Text("Día").tag(Optional(false)); Text("Noche").tag(Optional(true)) } }
                    row("Letra de los títulos") { Picker("Letra de los títulos", selection: $look.face) { ForEach(Face.allCases, id: \.self) { Text($0.name).tag($0) } } }
                    row("Biblioteca") { Picker("Biblioteca", selection: $look.shelf) { ForEach(ShelfLayout.allCases, id: \.self) { Text($0.name).tag($0) } } }
                }.card()
            }
            .padding(20)
        }
        .background(Color.page)
        .navigationTitle("Aspecto de la app").navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, @ViewBuilder _ picker: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(title).font(.footnote).foregroundStyle(Color.quiet); picker().pickerStyle(.segmented) }
    }

    /// The app in miniature.
    private struct Sketch: View {
        let skin: Skin
        private func c(_ p: Skin.Part) -> Color { Color(uiColor: skin.color(p)) }
        var body: some View {
            VStack(alignment: .leading, spacing: 7) {
                Text("Aa").font(.system(size: 20, weight: .medium, design: skin.face.design)).foregroundStyle(c(.ink))
                if skin.shelf == .list {
                    ForEach(0..<3, id: \.self) { i in HStack(spacing: 5) { RoundedRectangle(cornerRadius: 2).fill(i == 0 ? c(.leaf) : c(.quiet).opacity(0.5)).frame(width: 13, height: 18); Capsule().fill(c(.soft)).frame(height: 5) } }
                } else {
                    HStack(spacing: 5) { ForEach(0..<(skin.shelf == .big ? 2 : 3), id: \.self) { i in RoundedRectangle(cornerRadius: 3).fill(i == 0 ? c(.leaf) : c(.quiet).opacity(0.5)).aspectRatio(0.67, contentMode: .fit) } }.frame(height: 48)
                    Capsule().fill(c(.ink)).frame(width: 44, height: 11)
                }
            }
            .padding(11).frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
            .background(c(.page), in: RoundedRectangle(cornerRadius: 14))
        }
    }
}
