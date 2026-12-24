import LeerCore
import SwiftUI

extension Genre {
    var icon: String {
        switch self {
        case .negra: return "magnifyingglass"
        case .suspense: return "eye"
        case .fantasia: return "wand.and.stars"
        case .cienciaFiccion: return "globe"
        case .terror: return "moon.stars"
        case .romantica: return "heart"
        case .historica: return "crown"
        case .narrativa: return "text.book.closed"
        case .clasicos: return "building.columns"
        case .aventuras: return "map"
        case .juvenil: return "backpack"
        case .infantil: return "teddybear"
        case .humor: return "face.smiling"
        case .poesia: return "quote.opening"
        case .comic: return "rectangle.split.2x2"
        case .biografia: return "person"
        case .historia: return "clock.arrow.circlepath"
        case .ciencia: return "atom"
        case .ensayo: return "lightbulb"
        case .crecimiento: return "leaf"
        case .viajes: return "airplane"
        case .cocina: return "fork.knife"
        }
    }
}

/// A few questions the first time, so that suggestions have something to go by. Every one can be left without an answer.
struct TastesView: View {
    let done: (Bool) -> Void
    @EnvironmentObject private var model: AppModel
    @State private var step = 0
    @State private var l = Likings()
    @State private var typed = ""
    @State private var found: [String] = []
    @State private var looking = false
    @State private var missed = false
    /// Which way the questions are going.
    @State private var ahead = true
    @State private var finishing = false
    @Environment(\.accessibilityReduceMotion) private var still
    private static let last = 5

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { move(-1) } label: { Label(tr("Pregunta anterior"), systemImage: "chevron.left") }.buttonStyle(.icon).opacity(step > 0 ? 1 : 0).disabled(step == 0).accessibilityHidden(step == 0)
                Meter(value: Double(step + 1) / Double(Self.last + 1)).frame(maxWidth: 220).frame(maxWidth: .infinity)
                Button(tr("Saltar")) { done(false) }.buttonStyle(.quiet).padding(.trailing, 12)
            }
            .padding(.horizontal, 12)
            ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) { question }
                        .frame(maxWidth: 620, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 20).frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                // Each question starts at the top, and comes from the side it is on. The one that leaves only fades: it was drawn
                // before knowing which way the next one goes.
                .id(step)
                .transition(still ? .opacity : .asymmetric(insertion: .move(edge: ahead ? .trailing : .leading).combined(with: .opacity), removal: .opacity))
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.soft).frame(height: 1) }
            Button { if step == Self.last { finish() } else { move(1) } } label: { Text(step == Self.last ? tr("Empezar a descubrir") : tr("Seguir")).frame(maxWidth: 420) }
                .buttonStyle(.main).padding(.horizontal, 24).padding(.vertical, 12)
        }
        .background(Color.page.ignoresSafeArea())
        .task { if let old = await model.store?.likings() { l = old } }
    }

    private func move(_ n: Int) {
        let next = min(Self.last, max(0, step + n))
        guard next != step else { return }
        ahead = n > 0
        withAnimation(still ? .easeOut(duration: 0.2) : Motion.place) { step = next }
    }
    private func finish() {
        guard !finishing else { return }
        finishing = true
        let answers = l
        Task { await model.store?.setLikings(answers); done(true) }
    }

    @ViewBuilder private var question: some View {
        switch step {
        case 0:
            heading(tr("¿Qué te gusta leer?"), tr("Elige todo lo que quieras."))
            genres(\.genres, but: \.avoided)
        case 1:
            heading(tr("¿Hay algo que no quieras ver?"), tr("No te lo propondremos."))
            genres(\.avoided, but: \.genres)
        case 2:
            heading(tr("¿Qué buscas en un libro?"), tr("Puede ser más de una cosa."))
            choices(Mood.allCases.filter { $0 != .short }, \.moods) { $0.name }
        case 3:
            heading(tr("¿Cómo de largos?"), tr("Si te da igual, sigue sin elegir."))
            choices(Length.allCases, \.lengths) { $0.name }
        case 4:
            heading(tr("¿En qué idiomas lees?"), tr("Si te da igual, sigue sin elegir."))
            choices(["es", "en", "ca", "fr", "de", "it", "pt"].map(Tongue.init), Binding<Set<Tongue>>(get: { Set(l.languages.map(Tongue.init)) }, set: { l.languages = Set($0.map(\.id)) })) { $0.name }
        default:
            heading(tr("¿Tienes autores favoritos?"), tr("Busca los que estén en tu biblioteca."))
            authors
        }
    }
    private struct Tongue: Identifiable, Hashable {
        let id: String
        var name: String { (Language.locale.localizedString(forLanguageCode: id) ?? id).capitalized(with: Language.locale) }
    }

    private func heading(_ t: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(t).font(.title(size: 30)).foregroundStyle(Color.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(text).font(.subheadline).foregroundStyle(Color.quiet)
        }
    }
    private func genres(_ key: WritableKeyPath<Likings, Set<Genre>>, but other: WritableKeyPath<Likings, Set<Genre>>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
            ForEach(Genre.allCases) { g in
                option(g.name, icon: g.icon, on: l[keyPath: key].contains(g)) {
                    if l[keyPath: key].remove(g) == nil { l[keyPath: key].insert(g); l[keyPath: other].remove(g) }
                }
            }
        }
    }
    private func choices<T: Hashable & Identifiable>(_ all: [T], _ key: WritableKeyPath<Likings, Set<T>>, name: @escaping (T) -> String) -> some View {
        choices(all, Binding<Set<T>>(get: { l[keyPath: key] }, set: { l[keyPath: key] = $0 }), name: name)
    }
    private func choices<T: Hashable & Identifiable>(_ all: [T], _ chosen: Binding<Set<T>>, name: @escaping (T) -> String) -> some View {
        VStack(spacing: 10) {
            ForEach(all) { c in
                option(name(c), icon: nil, on: chosen.wrappedValue.contains(c)) { if chosen.wrappedValue.remove(c) == nil { chosen.wrappedValue.insert(c) } }
            }
        }
    }
    private func option(_ name: String, icon: String?, on: Bool, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: min(14, Appearance.shared.corners.block), style: .continuous)
        return Button { action(); Haptic.tap() } label: {
            HStack(spacing: 10) {
                if let icon { Image(systemName: icon).frame(width: 24).accessibilityHidden(true) }
                Text(name).font(.callout.weight(on ? .semibold : .regular)).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if on, icon != "checkmark" { Image(systemName: "checkmark").font(.footnote.weight(.bold)).accessibilityHidden(true) }
            }
            .padding(.horizontal, 14).padding(.vertical, 10).frame(maxWidth: .infinity, minHeight: 56, maxHeight: .infinity)
            .foregroundStyle(on ? Color.onMain : Color.ink).background(on ? Color.main : Color.surface, in: shape).contentShape(shape)
        }
        .buttonStyle(Pressed()).springs(on: on, Motion.touch).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var authors: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.quiet).accessibilityHidden(true)
                TextField(tr("Nombre del autor"), text: $typed).autocorrectionDisabled().textInputAutocapitalization(.words)
                if looking { ProgressView() }
            }
            .padding(.horizontal, 14).frame(minHeight: 48).background(Color.surface, in: Corners.pill)
            ForEach(l.authors, id: \.self) { a in option(a, icon: "checkmark", on: true) { l.authors.removeAll { $0 == a } } }
            ForEach(found.filter { !l.authors.contains($0) }, id: \.self) { a in option(a, icon: "plus", on: false) { l.authors.append(a); typed = "" } }
            if typed.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2, found.isEmpty, !looking { Text(missed ? tr("No se ha podido buscar. Comprueba la conexión.") : tr("Nadie con ese nombre en la biblioteca.")).font(.footnote).foregroundStyle(Color.quiet) }
        }
        .task(id: typed) { await look() }
    }
    private func look() async {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { found = []; looking = false; return }
        looking = true
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        var q = Query(); q.text = text
        let page = try? await model.api?.books(q, page: 0), books = page?.items ?? []
        guard !Task.isCancelled else { return }
        missed = page == nil
        // The search looks in titles too: only the names that have what was typed.
        var seen = Set<String>()
        found = Array(books.flatMap(\.authors).filter { a in text.split(separator: " ").allSatisfy { a.localizedStandardContains($0) } && seen.insert(a).inserted }.prefix(8))
        looking = false
    }
}
