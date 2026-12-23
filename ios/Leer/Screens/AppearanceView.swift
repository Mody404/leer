import LeerCore
import SwiftUI
import UIKit

/// Ready-made looks for the app, and the pieces to change one by one.
struct AppearanceView: View {
    @EnvironmentObject private var look: Appearance
    @State private var picked = Color.gray
    @State private var icon: String? = UIApplication.shared.alternateIconName
    @State private var iconProblem = false
    /// The ring around what is chosen goes from one to the other.
    @Namespace private var ring

    private static var accents: [(name: String, rgb: Int)] { [
        (tr("Teja"), 0xB4532A), (tr("Mostaza"), 0xC08A1E), (tr("Oliva"), 0x6B7A3A), (tr("Pino"), 0x2F6B47), (tr("Azul"), 0x2C6E9F), (tr("Violeta"), 0x6550A3), (tr("Frambuesa"), 0xA8325A),
    ] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PaperCard().card()
                Heading(title: tr("Plantillas"))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 14)], spacing: 18) { ForEach(Skin.all) { s in template(s) } }.settles(on: look.skin.id)
                Heading(title: tr("A tu gusto"))
                VStack(alignment: .leading, spacing: 18) {
                    accentRow
                    row(tr("Luz")) { Picker(tr("Luz"), selection: $look.dark) { Text(tr("Automática")).tag(Bool?.none); Text(tr("Día")).tag(Optional(false)); Text(tr("Noche")).tag(Optional(true)) } }.disabled(look.skin.alwaysDark)
                    if look.skin.alwaysDark { Text(tr("\(look.skin.name) es siempre oscura.")).font(.footnote).foregroundStyle(Color.quiet) }
                    row(tr("Letra de los títulos")) { Picker(tr("Letra de los títulos"), selection: $look.face) { ForEach(Face.allCases, id: \.self) { Text($0.name).tag($0) } } }
                    row(tr("Esquinas")) { Picker(tr("Esquinas"), selection: $look.corners) { ForEach(Corners.allCases, id: \.self) { Text($0.name).tag($0) } } }
                    row(tr("Biblioteca")) { Picker(tr("Biblioteca"), selection: $look.shelf) { ForEach(ShelfLayout.allCases, id: \.self) { Text($0.name).tag($0) } } }
                }
                .card()
                if UIApplication.shared.supportsAlternateIcons { icons }
            }
            .foregroundStyle(Color.ink).frame(maxWidth: 680).padding(20).frame(maxWidth: .infinity)
        }
        .background(Color.page)
        .navigationTitle(tr("Aspecto de la app")).navigationBarTitleDisplayMode(.inline)
        .alert(tr("No se ha podido cambiar el icono"), isPresented: $iconProblem) { Button(tr("Vale"), role: .cancel) {} }
    }

    private func template(_ s: Skin) -> some View {
        let chosen = look.skin.id == s.id
        return Button { look.choose(s); Haptic.tap() } label: {
            VStack(spacing: 8) {
                Sketch(skin: s).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.gray.opacity(0.25), lineWidth: 1))
                    .overlay { if chosen { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.ink, lineWidth: 2.5).matchedGeometryEffect(id: "plantilla", in: ring) } }
                Text(s.name).font(.system(.footnote, design: s.face.design).weight(chosen ? .semibold : .regular)).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
        .buttonStyle(Pressed()).accessibilityLabel(tr("Plantilla \(s.name)")).accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private var accentRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("Color de acento")).font(.footnote).foregroundStyle(Color.quiet)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], alignment: .leading, spacing: 4) {
                dot(tr("El de la plantilla"), look.skin.light[Skin.Part.leaf.rawValue], chosen: look.accent == nil, mark: "a") { look.accent = nil }
                ForEach(Self.accents, id: \.rgb) { a in dot(a.name, a.rgb, chosen: look.accent == a.rgb, mark: nil) { look.accent = a.rgb } }
                ColorPicker(tr("Otro color"), selection: $picked, supportsOpacity: false).labelsHidden().frame(width: 44, height: 44).accessibilityLabel(tr("Otro color"))
            }.settles(on: look.accent)
        }
        .onAppear { if let a = look.accent { picked = Color(rgb: a) } }
        // The picker says every colour the finger goes by: only the one it stays on counts.
        .task(id: picked) {
            let rgb = Self.number(picked)
            guard picked != Color.gray, rgb != look.accent else { return }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { look.accent = rgb }
        }
    }
    private func dot(_ name: String, _ rgb: Int, chosen: Bool, mark: String?, _ action: @escaping () -> Void) -> some View {
        Button { action(); Haptic.tap() } label: {
            Circle().fill(Color(rgb: rgb)).frame(width: 30, height: 30)
                .overlay { if let mark { Text(mark).font(.footnote.weight(.bold)).foregroundStyle(Color(rgb: Tone.over(rgb))) } }
                .padding(4).overlay { if chosen { Circle().strokeBorder(Color.ink, lineWidth: 2.5).matchedGeometryEffect(id: "acento", in: ring) } }
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(Pressed()).accessibilityLabel(tr("Acento: \(name)")).accessibilityAddTraits(chosen ? .isSelected : [])
    }
    private static func number(_ c: Color) -> Int {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        func part(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return part(r) << 16 | part(g) << 8 | part(b)
    }

    private func row(_ title: String, @ViewBuilder _ picker: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(title).font(.footnote).foregroundStyle(Color.quiet); picker().pickerStyle(.segmented) }
    }

    // MARK: The icon

    private struct IconLook { var file: String?; var name: String; var page: Int; var book: Int; var line: Int; var leaf: Int }
    private static var iconLooks: [IconLook] { [
        IconLook(file: nil, name: tr("Piedra"), page: 0xF2F1EE, book: 0x1C1C1A, line: 0xFFFFFF, leaf: 0x9DAC93),
        IconLook(file: "IconoNoche", name: tr("Noche"), page: 0x0F1626, book: 0xD9B26A, line: 0x0F1626, leaf: 0x7A5A1E),
        IconLook(file: "IconoCartel", name: tr("Cartel"), page: 0xF5C83B, book: 0x141414, line: 0xF5C83B, leaf: 0xFF7A5C),
        IconLook(file: "IconoPapel", name: tr("Papel"), page: 0xF5EEDF, book: 0x8A5A2B, line: 0xFFFBF2, leaf: 0xE9C48F),
    ] }
    private var icons: some View {
        VStack(alignment: .leading, spacing: 12) {
            Heading(title: tr("Icono"))
            HStack(alignment: .top, spacing: 14) {
                ForEach(Self.iconLooks, id: \.name) { i in
                    let chosen = icon == i.file
                    Button { change(to: i.file) } label: {
                        VStack(spacing: 6) {
                            sketch(i).padding(3).overlay { if chosen { RoundedRectangle(cornerRadius: 17).strokeBorder(Color.ink, lineWidth: 2.5).matchedGeometryEffect(id: "icono", in: ring) } }
                            Text(i.name).font(.caption).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Pressed()).accessibilityLabel(tr("Icono \(i.name)")).accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }.settles(on: icon)
        }
    }
    private func sketch(_ i: IconLook) -> some View {
        RoundedRectangle(cornerRadius: 14).fill(Color(rgb: i.page)).frame(width: 60, height: 60)
            .overlay {
                RoundedRectangle(cornerRadius: 3).fill(Color(rgb: i.book)).frame(width: 32, height: 41)
                    .overlay(alignment: .top) { Capsule().fill(Color(rgb: i.line)).frame(width: 18, height: 2.5).padding(.top, 10) }
                    .overlay(alignment: .bottom) { Capsule().fill(Color(rgb: i.leaf)).frame(width: 18, height: 2.5).padding(.bottom, 8) }
            }
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.gray.opacity(0.3), lineWidth: 0.5))
    }
    private func change(to name: String?) {
        guard name != icon else { return }
        Task {
            do { try await UIApplication.shared.setAlternateIconName(name); icon = name } catch { iconProblem = true }
        }
    }

    /// The app in miniature.
    private struct Sketch: View {
        let skin: Skin
        private func c(_ p: Skin.Part) -> Color { Color(uiColor: skin.color(p)) }
        private var corner: CGFloat { skin.corners == .square ? 0 : 3 }
        var body: some View {
            VStack(alignment: .leading, spacing: 7) {
                Text("Aa").font(.system(size: 20, weight: skin.heavy ? .black : .medium, design: skin.face.design)).foregroundStyle(c(.ink))
                if skin.shelf == .list {
                    ForEach(0..<3, id: \.self) { i in line(i) }
                } else {
                    HStack(spacing: 5) { ForEach(0..<(skin.shelf == .big ? 2 : 3), id: \.self) { i in RoundedRectangle(cornerRadius: corner).fill(i == 0 ? c(.leaf) : c(.quiet).opacity(0.5)).aspectRatio(0.67, contentMode: .fit) } }.frame(height: 48)
                    RoundedRectangle(cornerRadius: skin.corners == .square ? 0 : 5.5).fill(c(.ink)).frame(width: 44, height: 11)
                }
            }
            .padding(11)// All the same height, whatever each one draws: the names under them go in a line.
            .frame(maxWidth: .infinity).frame(height: 122, alignment: .topLeading)
            .background(c(.page), in: RoundedRectangle(cornerRadius: 14))
        }
        private func line(_ i: Int) -> some View {
            HStack(spacing: 5) {
                RoundedRectangle(cornerRadius: min(2, corner)).fill(i == 0 ? c(.leaf) : c(.quiet).opacity(0.5)).frame(width: 13, height: 18)
                Capsule().fill(c(skin.blocks == .ruled ? .ink : .soft)).frame(height: skin.blocks == .ruled ? 1 : 5)
            }
        }
    }
}
