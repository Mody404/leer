import LeerCore
import SwiftUI

/// Books one at a time: to the right the one that appeals, to the left the one that does not.
struct DiscoverView: View {
    struct Card: Identifiable {
        var suggestion: Suggestion, book: Book, facts: Facts?, kinds: Set<Genre>
        /// The one that gives it its colour: always the same.
        var kind: Genre? { kinds.min { $0.rawValue < $1.rawValue } }
        var id: String { book.id }
        var summary: String {
            let mine = Note.text(book.description ?? "")
            if mine.count < 120, let s = facts?.summary, s.count > mine.count { return s }
            return mine.isEmpty ? facts?.work?.text ?? "" : mine
        }
    }
    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var wide
    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage(FactsBook.key) private var online = true
    @State private var rest: [Suggestion] = []
    /// Ready to be shown, the one in sight first.
    @State private var cards: [Card] = []
    /// Nothing is known of what they are about: they wait until the others run out.
    @State private var silent: [Card] = []
    /// What the finger on the card is doing. Once it is known it does not change until the finger leaves.
    private enum Way { case side, down }
    @State private var way: Way?
    /// The last choice, with what was known of the tastes before it.
    @State private var last: (card: Card, wanted: Bool, before: [String: Double])?
    @State private var mood: Mood?
    @State private var drag = CGSize.zero
    @State private var batch = 0
    @State private var turn = 0
    @State private var filling = false
    @State private var over = false
    @State private var problem = ""
    @State private var likings = Likings()
    @State private var leaving = false
    /// A finger is on the card. The system may take the gesture away without saying that it ended.
    @GestureState private var held = false
    /// For which day and tastes the ones on screen were chosen.
    @State private var dealt = ""
    private var deal: String { "\(model.day)-\(model.tastesChanged)" }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) { moods; if wide == .regular { Spacer(); ways.buttonStyle(.framedIcon) } }.padding(.horizontal, 20)
            GeometryReader { g in
                ZStack {
                    if let c = cards.first {
                        if cards.count > 1 { face(cards[1], g.size).scaleEffect(still ? 1 : 0.94 + 0.06 * min(1, Double(abs(drag.width)) / 260)).allowsHitTesting(false).accessibilityHidden(true) }
                        face(c, g.size)
                            .overlay(alignment: .top) { verdict }
                            .offset(x: drag.width, y: drag.height * 0.15).rotationEffect(.degrees(still ? 0 : Double(drag.width / 28)))
                            .simultaneousGesture(swipe(g.size.width)).id(c.id)
                            // After the end of the gesture has been told, if it is.
                            .onChange(of: held) { h in if !h { Task { if !held { way = nil; if !leaving, drag != .zero { settle() } } } } }
                            .accessibilityElement(children: .contain)
                            .accessibilityAction(named: Text(tr("Me interesa"))) { choose(true) }
                            .accessibilityAction(named: Text(tr("Pasar"))) { choose(false) }
                    } else if !problem.isEmpty {
                        Blank(icon: "wifi.slash", title: tr("No se han podido traer libros"), text: problem) { Button(tr("Reintentar")) { Task { await start() } }.buttonStyle(Filled(secondary: true)).padding(.top, 6) }
                    } else if over {
                        Blank(icon: "checkmark.circle", title: tr("No hay más por ahora"), text: mood == nil ? tr("Vuelve mañana o pide otra tanda.") : tr("Prueba con otra cosa que te apetezca.")) {
                            Button(tr("Otra tanda")) { turn += 1; Task { await start() } }.buttonStyle(Filled(secondary: true)).padding(.top, 6)
                        }
                    } else { Ghost(height: g.size.height).accessibilityLabel(tr("Buscando libros para ti")) }
                }
                .frame(width: g.size.width, height: g.size.height)
            }
            .frame(maxWidth: 560).padding(.horizontal, 20)
            buttons.padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
        .background(Color.page)
        .navigationTitle(tr("Descubrir")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) { if wide != .regular { ways } }
        }
        // Coming back from the page of a book, or from another tab, goes on where it was.
        .task(id: deal) { if !cards.isEmpty || over, await stillGood() { dealt = deal; await fill() } else { await start() } }
        .whenBack(!problem.isEmpty) { await start() }
        .task(id: cards.first?.id) {
            guard online, let c = cards.first, c.facts == nil else { return }
            // The ones that are only passed by are not asked about.
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            let f = await FactsBook.shared.facts(for: c.book)
            if cards.first?.id == c.id { cards[0].facts = f }
        }
    }

    // MARK: What is seen

    /// Beside the tabs of an iPad there is no room for them: there they go on the page.
    @ViewBuilder private var ways: some View {
        NavigationLink(value: Room.duel) { Image(systemName: "rectangle.on.rectangle.angled") }.accessibilityLabel(tr("Duelo de libros"))
        Button { model.askingTastes = true } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel(tr("Cambiar tus gustos"))
    }

    /// Behind one button, and not in a row to slide: the finger that is after the card never ends up in it.
    private var moods: some View {
        Menu {
            Picker(tr("¿Qué te apetece?"), selection: $mood) {
                Text(tr("Todo")).tag(Mood?.none)
                ForEach(Mood.allCases) { m in Text(m.name).tag(Mood?.some(m)) }
            }
        } label: {
            HStack(spacing: 6) {
                Text(mood?.name ?? tr("¿Qué te apetece?")).font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .foregroundStyle(mood == nil ? Color.ink : Color.onMain).padding(.horizontal, 18).frame(minHeight: 44)
            .background(mood == nil ? Color.surface : Color.main, in: Corners.pill).contentShape(Rectangle())
        }
        .accessibilityLabel(tr("¿Qué te apetece?")).accessibilityValue(mood?.name ?? tr("Todo"))
        .onChange(of: mood) { _ in Haptic.tap(); Task { await start() } }
    }

    private func face(_ c: Card, _ size: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: Appearance.shared.corners.block, style: .continuous)
        return ScrollView {
            if c.summary.isEmpty { poster(c, size) } else { page(c, size) }
        }
        // While the card goes to a side, what it says stays still.
        .scrollDisabled(way == .side)
        .frame(width: min(size.width, 560), height: size.height)
        .background(Color.surface, in: shape).clipShape(shape)
        .shadow(color: .black.opacity(0.08), radius: 10, y: 3)
    }
    private func tone(_ c: Card) -> Color { c.kind.map { Color(rgb: $0.tone) } ?? Cover.tone(c.book.id) }
    private func page(_ c: Card, _ size: CGSize) -> some View {
            VStack(spacing: 12) {
                Cover(book: c.book, width: min(size.height > 700 ? 220 : 180, size.width * 0.44, max(90, size.height * 0.27))).padding(.vertical, 22).frame(maxWidth: .infinity)
                    .background { ZStack { tone(c); Scenery(kind: c.kind?.scene ?? .waves) }.padding(.horizontal, -20) }
                VStack(spacing: 4) {
                    Text(c.book.title).font(.title(.title2)).foregroundStyle(Color.ink)
                    if !c.book.authors.isEmpty { Text(c.book.authors.joined(separator: ", ")).font(.subheadline).foregroundStyle(Color.quiet) }
                }
                .multilineTextAlignment(.center)
                Text(facts(c)).font(.footnote).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
                if !c.suggestion.reason.isEmpty { Text(c.suggestion.reason).font(.footnote.weight(.semibold)).foregroundStyle(Color.leaf).multilineTextAlignment(.center) }
                    Text(c.summary).font(.system(.body, design: .serif)).lineSpacing(4).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
            }
            .padding(.horizontal, 20).padding(.bottom, 24)
    }
    /// Without a summary there is little to say, and the landscape takes the whole card instead of leaving it half empty.
    private func poster(_ c: Card, _ size: CGSize) -> some View {
        VStack(spacing: 14) {
            Cover(book: c.book, width: min(260, size.width * 0.5, max(90, size.height * 0.36))).padding(.bottom, 10)
            VStack(spacing: 4) {
                Text(c.book.title).font(.title(.title2))
                if !c.book.authors.isEmpty { Text(c.book.authors.joined(separator: ", ")).font(.subheadline) }
            }
            Text(facts(c)).font(.footnote)
            if !c.suggestion.reason.isEmpty { Text(c.suggestion.reason).font(.footnote.weight(.semibold)) }
            Text(tr("Este libro no tiene resumen.")).font(.footnote).opacity(0.85)
        }
        .foregroundStyle(.white).multilineTextAlignment(.center)
        .padding(24).frame(maxWidth: .infinity, minHeight: size.height)
        // A little darker than usual: here the words lie over the drawing.
        .background { ZStack { tone(c); Color.black.opacity(0.18); Scenery(kind: c.kind?.scene ?? .waves) } }
    }
    private func facts(_ c: Card) -> String {
        let kinds = c.kinds.map(\.name).sorted()
        let score = c.facts?.scores.max { $0.votes < $1.votes }.map { tr("\($0.stars.formatted(.number.precision(.fractionLength(1)).locale(Language.locale))) de 5 en \($0.source)") }
        return ([kinds.isEmpty ? (c.book.category.isEmpty ? nil : c.book.category) : kinds.prefix(3).joined(separator: ", "), c.book.series, c.facts?.pages.map { tr("unas \($0) páginas") }, c.book.year ?? c.facts?.year.map(String.init), score] as [String?]).compactMap { $0 }.joined(separator: "\n")
    }
    @ViewBuilder private var verdict: some View {
        if abs(drag.width) > 30 {
            let yes = drag.width > 0
            Label(yes ? tr("Me interesa") : tr("Pasar"), systemImage: yes ? "bookmark.fill" : "xmark").font(.headline).foregroundStyle(yes ? Color.onLeaf : Color.onInk)
                .padding(.horizontal, 18).padding(.vertical, 10).background(yes ? Color.leaf : Color.ink, in: Corners.pill)
                .padding(.top, 16).opacity(min(1, Double(abs(drag.width) - 30) / 60)).accessibilityHidden(true)
        }
    }

    private var buttons: some View {
        HStack(spacing: 18) {
            round("arrow.uturn.backward", tr("Deshacer"), small: true) { undo() }.disabled(last == nil || leaving).opacity(last == nil ? 0.4 : 1)
            round("xmark", tr("Pasar")) { choose(false) }.disabled(cards.isEmpty || leaving)
            round("bookmark.fill", tr("Me interesa"), filled: true) { choose(true) }.disabled(cards.isEmpty || leaving)
            round("info", tr("Ver la ficha"), small: true) { if let b = cards.first?.book { model.go(b, in: .discover) } }.disabled(cards.isEmpty)
        }
    }
    private func round(_ icon: String, _ label: String, small: Bool = false, filled: Bool = false, action: @escaping () -> Void) -> some View {
        let side: CGFloat = small ? 48 : 62
        return Button(action: action) {
            Image(systemName: icon).font(.system(size: small ? 17 : 23, weight: .semibold)).frame(width: side, height: side)
                .foregroundStyle(filled ? Color.onLeaf : Color.ink).background(filled ? Color.leaf : Color.surface, in: Circle()).contentShape(Circle())
        }
        .buttonStyle(Pressed()).accessibilityLabel(label)
    }

    // MARK: Choosing

    private func swipe(_ width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 18)
            .updating($held) { _, h, _ in h = true }
            .onChanged { d in
                // The one before is still on its way out: this finger came too soon to be about the next.
                guard !leaving else { return }
                // Up and down is for reading the summary, and a finger that began reading does not throw the card away.
                if way == nil { way = abs(d.translation.width) > abs(d.translation.height) * 1.5 ? .side : .down }
                if way == .side { drag = d.translation }
            }
            .onEnded { d in
                defer { way = nil }
                guard drag != .zero, !leaving else { return }
                if abs(d.translation.width) > width * 0.28 || abs(d.predictedEndTranslation.width) > width * 0.8 { choose(d.translation.width > 0) }
                else { settle() }
            }
    }
    private func settle() { withAnimation(still ? nil : Motion.place) { drag = .zero } }
    private func choose(_ wanted: Bool) {
        guard let c = cards.first, !leaving else { return }
        leaving = true
        Haptic.tap()
        withAnimation(.easeIn(duration: still ? 0 : 0.18)) { drag = CGSize(width: wanted ? 1100 : -1100, height: drag.height) }
        let before = likings.lean
        likings.learn(c.kinds, wanted: wanted)
        let learned = likings
        Task {
            // It is written down meanwhile: the next one does not wait for it.
            let store = model.store
            let writing = Task { if !wanted { await store?.hideSuggestion(c.id) }; await store?.setLikings(learned) }
            if wanted { model.wish(c.book, true, quietly: true); model.say(tr("Guardado en Quiero leer")) }
            if !still { try? await Task.sleep(for: .milliseconds(190)) }
            if cards.first?.id == c.id { cards.removeFirst() }
            last = (c, wanted, before); drag = .zero; leaving = false
            await writing.value
            await fill()
        }
    }
    private func undo() {
        guard let (c, wanted, before) = last else { return }
        last = nil
        // As it was, and not one step back: what had reached its limit did not move.
        likings.lean = before
        let learned = likings
        withAnimation(.easeOut(duration: 0.2)) { cards.insert(c, at: 0) }
        Haptic.tap()
        Task {
            if wanted { model.wish(c.book, false, quietly: true) } else { await model.store?.showSuggestion(c.id) }
            await model.store?.setLikings(learned)
        }
    }

    // MARK: Fetching

    /// Whether the ones on screen will do. What came from another device is most times a list or a word, and says nothing of tastes:
    /// it would be a pity to take away the card being read.
    private func stillGood() async -> Bool {
        if dealt == deal { return true }
        guard dealt.hasPrefix(model.day + "-"), let store = model.store else { return false }
        var now = await store.tastes().likings ?? Likings(), then = likings
        now.lean = [:]; then.lean = [:]
        guard now == then else { return false }
        let hidden = await store.hiddenSuggestions()
        cards.removeAll { hidden.contains($0.id) }; rest.removeAll { hidden.contains($0.id) }; silent.removeAll { hidden.contains($0.id) }
        return !(cards.isEmpty && rest.isEmpty && silent.isEmpty)
    }

    private func start() async {
        guard let api = model.api, let store = model.store else { return }
        batch += 1
        let mine = batch
        cards = []; rest = []; silent = []; over = false; problem = ""; last = nil; filling = false
        let day = "\(Day.today())-\(turn)", tastes = await store.tastes(), hidden = await store.hiddenSuggestions()
        likings = tastes.likings ?? Likings()
        do {
            let h = try await api.history(day: Day.today())
            let suited = await api.suggestions(from: h, day: day, hidden: hidden, tastes: tastes)
            let deck = await Suggestions.deck(suited: suited, from: h, tastes: tastes, hidden: hidden, day: day) { try await api.books($0, page: $1) }
            guard mine == batch, !Task.isCancelled else { return }
            // The ones the server has a summary of go first.
            rest = deck.filter { $0.book.about == true } + deck.filter { $0.book.about != true }; dealt = deal
            await fill()
        } catch { if mine == batch, !Task.isCancelled { problem = model.message(error) } }
    }

    /// Keeps a few ready, so that the next one is there at once.
    private func fill() async {
        guard !filling else { return }
        filling = true
        let mine = batch, wantsMood = mood
        var spare: [Card] = [], misses = 0, bare = 0
        // After a few in a row without a word about them, better show one than keep the person waiting.
        while mine == batch, cards.count < 3, !rest.isEmpty, !(cards.isEmpty && bare >= 6) {
            let s = rest.removeFirst()
            let ready = await prepare(s)
            guard mine == batch else { return }
            // The person went to another screen: what came may be half of it. It is asked again on coming back.
            if Task.isCancelled { rest = [s] + spare.map(\.suggestion) + rest; filling = false; return }
            guard let c = ready else { continue }
            if likings.avoids(c.kinds) { continue }
            if let wantsMood {
                switch wantsMood.fits(c.kinds, pages: c.facts?.pages) {
                case true?: break
                case false?: misses += 1; if misses > 25 { rest = [] }; continue
                case nil: spare.append(c); misses += 1; if misses > 25 { rest = [] }; continue
                }
            }
            if c.summary.isEmpty { silent.append(c); bare += 1 } else { cards.append(c) }
        }
        guard mine == batch else { return }
        if cards.isEmpty, !silent.isEmpty { cards = Array(silent.prefix(3)); silent.removeFirst(cards.count) }
        // Of these nothing is known. Better than nothing at all.
        if cards.isEmpty { cards = Array(spare.prefix(3)); rest = spare.dropFirst(3).map(\.suggestion) }
        over = cards.isEmpty
        filling = false
    }
    private func prepare(_ s: Suggestion) async -> Card? {
        let book = (try? await model.api?.book(s.id)) ?? s.book
        var kinds = Genre.of(book.category)
        // The catalogues let few questions through: only those that are needed to show the card. The rest, once it is in sight.
        let f = online && (Note.text(book.description ?? "").count < 120 || kinds.isEmpty || mood == .short) ? await FactsBook.shared.facts(for: book) : nil
        if kinds.isEmpty { kinds = Genre.of(f?.genres ?? []) }
        if !kinds.isEmpty { await Learned.shared.note(book, kinds) }
        return Card(suggestion: s, book: book, facts: f, kinds: kinds)
    }
}
