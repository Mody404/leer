import LeerCore
import SwiftUI

/// What is changed most often comes first; the rest waits one step further in.
struct SettingsSheet: View {
    @Binding var settings: ReaderSettings
    let isPDF: Bool
    /// What is changed stays in this book.
    @Binding var own: Bool
    @State private var height = PresentationDetent.medium
    @State private var resetting = false
    @Environment(\.dismiss) private var dismiss
    @Namespace private var ring
    @Environment(\.accessibilityReduceMotion) private var still
    /// On a phone the page itself shows over the sheet until it is pulled up.
    private var hidesPage: Bool { height == .large || UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        NavigationStack {
            Form {
                // What is changed most, all in sight without pulling the sheet up.
                Section {
                    themes
                    HStack(spacing: 12) {
                        Image(systemName: "sun.min").foregroundStyle(.secondary).accessibilityHidden(true)
                        Slider(value: $settings.brightness, in: 0.3...1).accessibilityLabel(tr("Brillo de la página"))
                        Image(systemName: "sun.max").foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    if !isPDF { SizeRow(size: $settings.size) }
                }
                Section { PaperCard().padding(.vertical, 4) }
                if isPDF { pdf } else { text }
                Section(tr("Perfiles")) { ProfileRow(settings: $settings) }
                Section {
                    NavigationLink { WarmPage(settings: $settings) } label: { LabeledContent { Text(settings.warm.name) } label: { row(tr("Luz cálida"), "moon.haze") } }
                    NavigationLink { TurningPage(settings: $settings, isPDF: isPDF) } label: { row(tr("Pasar página"), "hand.tap") }
                    NavigationLink { HelpPage(settings: $settings, isPDF: isPDF) } label: { row(tr("Ayudas para leer"), "eyeglasses") }
                }
                Section {
                    if !isPDF {
                        Picker(tr("Al pie de la página"), selection: $settings.foot) { ForEach(ReaderSettings.Foot.allCases, id: \.self) { Text($0.name).tag($0) } }
                    }
                    // The iPad only turns the screen as the person holds it.
                    if UIDevice.current.userInterfaceIdiom == .phone {
                        Picker(tr("Giro de la pantalla"), selection: $settings.way) { ForEach(ReaderSettings.Way.allCases, id: \.self) { Text($0.name).tag($0) } }
                    }
                    Toggle(tr("Pantalla siempre encendida"), isOn: $settings.awake)
                }
                Section {
                    Toggle(tr("Solo para este libro"), isOn: $own)
                    Button(tr("Como al principio")) { resetting = true }.disabled(settings == ReaderSettings())
                        .confirmationDialog(tr("¿Dejar los ajustes como al principio?"), isPresented: $resetting, titleVisibility: .visible) {
                            Button(tr("Como al principio"), role: .destructive) { settings = ReaderSettings() }
                            Button(tr("Cancelar"), role: .cancel) {}
                        } message: { Text(own ? tr("Cambian solo los de este libro. Tus perfiles se quedan.") : tr("Cambian la letra, los colores, los gestos y todo lo demás. Tus perfiles se quedan.")) }
                } footer: { Text(own ? tr("Lo que cambies aquí no toca a los demás libros. Al quitarlo, este vuelve a los ajustes de todos.") : tr("Los ajustes son los mismos en todos los libros.")) }
            }
            .navigationTitle(tr("Ajustes de lectura")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(tr("Listo")) { dismiss() } } }
        }
        .tint(Color.leafOnBar).toggleStyle(.soft).onPaper()
        .presentationDetents([.medium, .large], selection: $height)
    }

    private func row(_ title: String, _ icon: String) -> some View {
        Label { Text(title) } icon: { Image(systemName: icon).foregroundStyle(.secondary) }
    }
    private var themes: some View {
        HStack {
            ForEach(ReaderTheme.allCases) { t in
                let chosen: Bool = settings.theme == t
                Button { settings.theme = t } label: {
                    ThemeDot(theme: t)
                        .overlay(Circle().strokeBorder(Color.gray.opacity(0.35), lineWidth: 1))
                        .overlay { Ring(on: chosen, name: "tema", space: ring, shape: Circle(), width: 2).padding(-4) }
                        .frame(maxWidth: .infinity, minHeight: 50).contentShape(Rectangle())
                }
                .buttonStyle(Springy())
                .accessibilityLabel(tr("Tema \(t.name.lowercased())")).accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .animation(still ? nil : Motion.place, value: settings.theme)
    }

    private var pdf: some View {
        Section {
            Toggle(tr("Colores del tema en las páginas"), isOn: $settings.pdfTint)
            Toggle(tr("Recortar los márgenes blancos"), isOn: $settings.pdfTrim)
            Toggle(tr("Ver cada página entera"), isOn: $settings.wholePages)
            if UIDevice.current.userInterfaceIdiom == .pad { Toggle(tr("Dos páginas juntas en horizontal"), isOn: $settings.pdfPair).disabled(!settings.wholePages) }
        }
    }

    private var text: some View {
        Section {
            if hidesPage { TextSample(settings: settings) }
            Picker(tr("Letra"), selection: $settings.font) { ForEach(ReaderSettings.fonts, id: \.name) { Text($0.name).tag($0.family) } }
            Picker(tr("Interlineado"), selection: $settings.spacing) {
                Text(tr("El del libro")).tag(Double?.none)
                ForEach([1.2, 1.4, 1.6, 1.8, 2.0], id: \.self) { (v: Double) in Text(v.formatted(.number.precision(.fractionLength(1)).locale(Language.locale))).tag(Optional(v)) }
            }
            Stepper(value: $settings.margins, in: 0.5...2.5, step: 0.25) { Amount(title: tr("Márgenes"), value: percent(settings.margins)) }
            NavigationLink { TextPage(settings: $settings, hidesPage: hidesPage) } label: { row(tr("Más sobre el texto"), "text.alignleft") }
        }
    }
    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded())) %" }
}

/// A small letter and a large one, with a good place for the finger, and the size between them.
private struct SizeRow: View {
    @Binding var size: Double
    private static let range = 0.6...2.6
    private var text: String { "\(Int((size * 100).rounded())) %" }

    var body: some View {
        HStack(spacing: 8) {
            step(-0.1, 15)
            Text(text).font(.subheadline).monospacedDigit().foregroundStyle(.secondary).rolls(on: text).frame(minWidth: 64)
            step(0.1, 24)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(tr("Tamaño")).accessibilityValue(text)
        .accessibilityAdjustableAction { way in change(way == .increment ? 0.1 : -0.1) }
    }
    /// Adding tenths leaves crumbs.
    private func change(_ by: Double) { size = min(Self.range.upperBound, max(Self.range.lowerBound, ((size + by) * 10).rounded() / 10)) }
    private func step(_ by: Double, _ letter: CGFloat) -> some View {
        let most: Bool = by < 0 ? size <= Self.range.lowerBound + 0.001 : size >= Self.range.upperBound - 0.001
        return Button { change(by); Haptic.tap() } label: {
            Text(verbatim: "A").font(.system(size: letter, weight: .medium, design: .serif)).foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity, minHeight: 44).background(Color.primary.opacity(0.07), in: Capsule()).contentShape(Rectangle())
        }
        .buttonStyle(Springy()).disabled(most)
    }
}

/// A number that turns over when it changes.
private struct Amount: View {
    let title: String, value: String
    var body: some View {
        LabeledContent(title) { Text(value).monospacedDigit().rolls(on: value) }
    }
}

/// How the text would look, for when the sheet hides the page. Close to it, not the same: it is not the engine of the book that draws it.
private struct TextSample: View {
    let settings: ReaderSettings
    @Environment(\.colorScheme) private var scheme
    private var size: CGFloat { 16 * CGFloat(settings.size) }

    var body: some View {
        let paper: ReaderTheme.Paper = settings.paper(deviceIsDark: scheme == .dark, night: settings.isNight)
        VStack(alignment: .leading, spacing: size * CGFloat(0.3 + settings.paragraphs)) {
            line(tr("Al caer la tarde el mar se quedó en calma, y el faro empezó a girar despacio."))
            line(tr("Nadie dijo nada durante un buen rato."))
        }
        .font(font).fontWeight(settings.bold ? .semibold : .regular)
        .lineSpacing(max(0, CGFloat((settings.spacing ?? 1.4) - 1.2)) * size)
        .foregroundStyle(Color(rgb: paper.text))
        .padding(.horizontal, 18 * CGFloat(settings.margins)).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 190, alignment: .top).clipped()
        .background(Color(rgb: paper.background))
        .listRowInsets(EdgeInsets()).accessibilityHidden(true)
    }
    private var font: Font { settings.font.isEmpty ? .system(size: size, design: .serif) : .custom(settings.font, fixedSize: size) }
    /// The room between words goes on the spaces, one by one.
    private func line(_ s: String) -> Text {
        let near: CGFloat = size * CGFloat(settings.letters), apart: CGFloat = near + size * CGFloat(settings.words)
        var all = Text(verbatim: "")
        for (i, w) in s.split(separator: " ").enumerated() {
            if i > 0 { all = all + Text(verbatim: " ").kerning(apart) }
            all = all + Text(verbatim: String(w)).kerning(near)
        }
        return all
    }
}

private struct ThemeDot: View {
    let theme: ReaderTheme
    private var halves: LinearGradient {
        LinearGradient(stops: [Gradient.Stop(color: .white, location: 0.5), Gradient.Stop(color: Color(rgb: 0x2B2B29), location: 0.5)], startPoint: .leading, endPoint: .trailing)
    }
    var body: some View {
        let paper: ReaderTheme.Paper = theme.paper(deviceIsDark: false)
        ZStack {
            if theme == .auto { Circle().fill(halves) } else {
                Circle().fill(Color(rgb: paper.background))
                Text("a").font(.system(.body, design: .serif)).foregroundStyle(Color(rgb: paper.text))
            }
        }
        .frame(width: 40, height: 40)
    }
}

private struct ProfileRow: View {
    @Binding var settings: ReaderSettings
    @ObservedObject private var profiles = Profiles.shared
    @State private var naming = false
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var name = ""

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(profiles.list) { p in chip(p) }
                Button { name = ""; naming = true } label: { Image(systemName: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(Color.ink).frame(width: 44, height: 36).background(Color.soft, in: Capsule()).frame(minHeight: 44).contentShape(Rectangle()) }
                    .buttonStyle(Springy()).accessibilityLabel(tr("Guardar estos ajustes como perfil"))
            }
        }
        .alert(tr("Nuevo perfil"), isPresented: $naming) {
            TextField(tr("Nombre"), text: $name)
            Button(tr("Cancelar"), role: .cancel) {}
            Button(tr("Guardar")) { profiles.add(name, settings) }
        } message: { Text(tr("Guarda los colores, la letra y los espacios de ahora para volver a ponerlos con un toque.")) }
    }

    private func chip(_ p: ReadingProfile) -> some View {
        let worn: Bool = p.applied(to: settings) == settings
        return Button { settings = p.applied(to: settings) } label: {
            Text(p.name).font(.subheadline.weight(.medium)).lineLimit(1)
                .padding(.horizontal, 16).frame(minHeight: 36)
                .foregroundStyle(worn ? Color.onMain : Color.ink)
                .background(worn ? Color.main : Color.soft, in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(Springy()).animation(still ? nil : Motion.touch, value: worn)
        .accessibilityLabel(tr("Perfil \(p.name)")).accessibilityAddTraits(worn ? .isSelected : [])
        .contextMenu {
            Button { profiles.update(p, settings) } label: { Label(tr("Guardar aquí los ajustes de ahora"), systemImage: "square.and.arrow.down") }
            Button(role: .destructive) { profiles.remove(p) } label: { Label(tr("Quitar perfil"), systemImage: "trash") }
        }
    }
}

private struct TextPage: View {
    @Binding var settings: ReaderSettings
    let hidesPage: Bool
    var body: some View {
        Form {
            if hidesPage { Section { TextSample(settings: settings) } }
            Section {
                Toggle(tr("Letra más gruesa"), isOn: $settings.bold)
                Picker(tr("Alineación"), selection: $settings.align) { ForEach(ReaderSettings.Align.allCases, id: \.self) { Text($0.name).tag($0) } }
                Toggle(tr("Partir palabras con guion"), isOn: $settings.hyphens)
                Picker(tr("Columnas"), selection: $settings.columns) { ForEach(ReaderSettings.Columns.allCases, id: \.self) { Text($0.name).tag($0) } }.disabled(settings.scroll)
            } footer: { Text(tr("Las dos columnas se usan cuando la pantalla es lo bastante ancha.")) }
            Section(tr("Más espacio")) {
                room(tr("Entre letras"), $settings.letters, 0.5, 0.05)
                room(tr("Entre palabras"), $settings.words, 1, 0.1)
                room(tr("Entre párrafos"), $settings.paragraphs, 2, 0.1)
            }
        }
        .navigationTitle(tr("Texto")).navigationBarTitleDisplayMode(.inline)
    }
    private func room(_ title: String, _ value: Binding<Double>, _ most: Double, _ step: Double) -> some View {
        // Adding tenths leaves crumbs, and zero has a meaning of its own.
        let clean: Binding<Double> = Binding<Double>(get: { value.wrappedValue }, set: { value.wrappedValue = ($0 * 100).rounded() / 100 })
        let now: Double = value.wrappedValue
        return Stepper(value: clean, in: 0...most, step: step) { Amount(title: title, value: now == 0 ? tr("El del libro") : "+\(Int((now * 100).rounded())) %") }
    }
}

private struct TurningPage: View {
    @Binding var settings: ReaderSettings
    let isPDF: Bool
    private var scrolls: Bool { isPDF ? !settings.wholePages : settings.scroll }

    var body: some View {
        Form {
            Section {
                if !isPDF { Toggle(tr("Desplazar en vez de pasar páginas"), isOn: $settings.scroll) }
                Picker(tr("Efecto"), selection: $settings.turn) { ForEach(PageTurn.allCases, id: \.self) { Text($0.name).tag($0) } }.disabled(scrolls)
                Toggle(tr("Vibración suave"), isOn: $settings.haptic).disabled(scrolls)
            }
            Section {
                Zones(side: settings.side, oneHand: settings.oneHand)
                Slider(value: $settings.side, in: 0.15...0.45, step: 0.05).accessibilityLabel(tr("Ancho de los lados"))
                    .accessibilityValue("\(Int((settings.side * 100).rounded())) %")
                Toggle(tr("Avanzar tocando cualquier lado"), isOn: $settings.oneHand)
            } header: { Text(tr("Dónde tocar")) } footer: { Text(tr("Para leer con una mano: deslizar el dedo hacia el otro lado sigue volviendo atrás.")) }
            .disabled(scrolls)
            Section {
                Toggle(tr("Doble toque para ver los controles"), isOn: $settings.doubleTap)
            } footer: { Text(tr("Sin esto, tocar dos veces seguidas en un lado pasa dos páginas.")) }
            Section {
                Toggle(tr("Brillo con el dedo en el borde izquierdo"), isOn: $settings.edgeLight)
                Toggle(tr("Marcador al deslizar hacia abajo"), isOn: $settings.swipeMark)
            } header: { Text(tr("Gestos")) } footer: { Text(tr("El dedo sube o baja por el borde de la página para cambiar el brillo. Deslizarlo hacia abajo pone un marcador, o lo quita si ya lo había.")) }
            .disabled(scrolls)
            if UIDevice.current.userInterfaceIdiom == .pad {
                Section {
                    if isPDF { Picker(tr("El lápiz"), selection: $settings.pencilWrites) { Text(tr("Escribe")).tag(true); Text(tr("Subraya")).tag(false) }.pickerStyle(.segmented) } else { Toggle(tr("Subrayar al pasar el lápiz"), isOn: $settings.pencilMarks) }
                } header: { Text(verbatim: "Apple Pencil") } footer: { Text(isPDF ? tr("Lo que escribes se guarda en este dispositivo, sin tocar el archivo.") : tr("Pasa el lápiz sobre el texto y queda subrayado. Con el dedo todo sigue igual.")) }
            }
        }
        .navigationTitle(tr("Pasar página")).navigationBarTitleDisplayMode(.inline)
    }

    private struct Zones: View {
        let side: Double, oneHand: Bool
        var body: some View {
            GeometryReader { g in
                HStack(spacing: 2) {
                    part(oneHand ? "chevron.right" : "chevron.left", on: true).frame(width: g.size.width * side)
                    part("slider.horizontal.3", on: false)
                    part("chevron.right", on: true).frame(width: g.size.width * side)
                }
            }
            .frame(height: 64).accessibilityHidden(true)
        }
        private func part(_ icon: String, on: Bool) -> some View {
            RoundedRectangle(cornerRadius: 8).fill(Color(uiColor: .secondarySystemFill).opacity(on ? 1 : 0.35)).overlay { Image(systemName: icon).foregroundStyle(.secondary) }
        }
    }
}

private struct WarmPage: View {
    @Binding var settings: ReaderSettings
    var body: some View {
        Form {
            Section {
                Picker(tr("Luz cálida"), selection: $settings.warm) { ForEach(ReaderSettings.Warm.allCases, id: \.self) { Text($0.name).tag($0) } }.pickerStyle(.inline).labelsHidden()
            } footer: { Text(tr("Quita azul a la página para que canse menos la vista antes de dormir.")) }
            if settings.warm != .never {
                Section(tr("Intensidad")) { Slider(value: $settings.warmth, in: 0.1...1).accessibilityLabel(tr("Intensidad de la luz cálida")) }
            }
            if settings.warm == .hours {
                Section(tr("Horas")) {
                    DatePicker(tr("Desde"), selection: hour($settings.warmFrom), displayedComponents: .hourAndMinute)
                    DatePicker(tr("Hasta"), selection: hour($settings.warmTo), displayedComponents: .hourAndMinute)
                }
            }
        }
        .navigationTitle(tr("Luz cálida")).navigationBarTitleDisplayMode(.inline)
    }
    private func hour(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding<Date>(
            get: { Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: Date()) ?? Date() },
            set: { let c = Calendar.current.dateComponents([.hour, .minute], from: $0); minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0) }
        )
    }
}

private struct HelpPage: View {
    @Binding var settings: ReaderSettings
    let isPDF: Bool
    var body: some View {
        Form {
            Section {
                Picker(tr("Recordar descansar"), selection: $settings.rest) {
                    Text(tr("Nunca")).tag(0)
                    ForEach([15, 20, 30, 45, 60], id: \.self) { (n: Int) in Text(tr("Cada \(n) minutos")).tag(n) }
                }
            } footer: { Text(tr("Un aviso breve al pie de la página, sin sonido, para apartar la vista un momento.")) }
            // In a PDF too: it is the same setting, and once chosen it has to be possible to take it off from any book.
            ruler
            if !isPDF { scrolling }
        }
        .navigationTitle(tr("Ayudas para leer")).navigationBarTitleDisplayMode(.inline)
    }
    private var ruler: some View {
        Section {
            Toggle(tr("Regla de lectura"), isOn: $settings.ruler)
            if settings.ruler { Slider(value: $settings.rulerHeight, in: 44...220).accessibilityLabel(tr("Altura de la regla")) }
        } footer: { Text(tr("Una franja clara para no perder la línea. Se mueve arrastrando su tirador, a la derecha de la página.")) }
    }
    private var scrolling: some View {
        Section {
            LabeledContent(tr("Velocidad"), value: speed)
            Slider(value: $settings.scrollSpeed, in: 8...120).accessibilityLabel(tr("Velocidad del avance automático")).accessibilityValue(speed)
        } header: { Text(tr("Avance automático")) } footer: {
            Text(settings.scroll ? tr("Con los controles a la vista, toca «Avanzar solo». Para pararlo, toca la página.") : tr("Funciona al desplazar en vez de pasar páginas, que se elige en «Pasar página»."))
        }
    }
    private var speed: String { settings.scrollSpeed < 20 ? tr("Lenta") : settings.scrollSpeed < 45 ? tr("Normal") : settings.scrollSpeed < 80 ? tr("Rápida") : tr("Muy rápida") }
}
