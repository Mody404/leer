import AVFoundation
import Combine
import LeerCore
import MediaPlayer
import ReadiumNavigator
import ReadiumShared
import UIKit

/// Reads the book aloud, sentence by sentence, turning the pages as it goes. It carries on with the screen locked.
@MainActor
final class Voice: NSObject, ObservableObject {
    enum Sleep: Hashable { case off, minutes(Int), chapter }
    @Published private(set) var playing = false
    @Published var sleep = Sleep.off { didSet { armTimer() } }
    var rate: Double { didSet { rater.rate = rate } }

    private let synthesizer: PublicationSpeechSynthesizer
    private let navigator: EPUBNavigatorViewController
    private let book: Book
    private let rater: Rater
    private let ended: (String?) -> Void
    private var timer: Task<Void, Never>?
    private var chapter: String?
    private var following = false
    private var lastMove = Date.distantPast
    private var commands: [(MPRemoteCommand, Any)] = []

    init?(publication: Publication, navigator: EPUBNavigatorViewController, book: Book, rate: Double, ended: @escaping (String?) -> Void) {
        let rater = Rater(rate: rate)
        guard let s = PublicationSpeechSynthesizer(publication: publication, config: .init(defaultLanguage: publication.metadata.language ?? Language(code: .bcp47("es"))),
                                                   engineFactory: { AVTTSEngine(delegate: rater) }) else { return nil }
        synthesizer = s; self.navigator = navigator; self.book = book; self.rater = rater; self.rate = rate; self.ended = ended
        super.init()
        s.delegate = self
        let center = MPRemoteCommandCenter.shared()
        for (command, action) in [(center.playCommand, { [weak self] in self?.synthesizer.resume() }), (center.pauseCommand, { [weak self] in self?.synthesizer.pause() }),
                                  (center.togglePlayPauseCommand, { [weak self] in self?.synthesizer.pauseOrResume() }),
                                  (center.nextTrackCommand, { [weak self] in self?.synthesizer.next() }), (center.previousTrackCommand, { [weak self] in self?.synthesizer.previous() })] as [(MPRemoteCommand, @MainActor () -> Void)] {
            commands.append((command, command.addTarget { _ in Task { @MainActor in action() }; return .success }))
        }
    }

    func start(from l: Locator? = nil) {
        Task {
            let from: Locator?
            if let l { from = l } else { from = await navigator.firstVisibleElementLocator() }
            chapter = nil
            synthesizer.start(from: from)
        }
    }
    func toggle() { synthesizer.pauseOrResume() }
    func next() { synthesizer.next() }
    func previous() { synthesizer.previous() }
    func stop() { synthesizer.stop() }

    private func armTimer() {
        timer?.cancel()
        guard case .minutes(let n) = sleep else { return }
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(n * 60))
            if !Task.isCancelled { self?.synthesizer.pause(); self?.sleep = .off }
        }
    }

    private func finish(_ problem: String? = nil) {
        timer?.cancel()
        playing = false
        navigator.apply(decorations: [], in: "voz")
        for (c, t) in commands { c.removeTarget(t) }
        commands = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        ended(problem)
    }

    private func follow(_ l: Locator) {
        // Once a second at most: this runs for every word.
        guard !following, Date().timeIntervalSince(lastMove) > 1, UIApplication.shared.applicationState == .active else { return }
        following = true; lastMove = Date()
        Task { _ = await navigator.go(to: l, options: .none); following = false }
    }
}

extension Voice: PublicationSpeechSynthesizerDelegate {
    nonisolated func publicationSpeechSynthesizer(_ s: PublicationSpeechSynthesizer, stateDidChange state: PublicationSpeechSynthesizer.State) {
        Task { @MainActor in changed(state) }
    }
    nonisolated func publicationSpeechSynthesizer(_ s: PublicationSpeechSynthesizer, utterance: PublicationSpeechSynthesizer.Utterance, didFailWithError error: PublicationSpeechSynthesizer.Error) {
        Task { @MainActor in s.delegate = nil; s.stop(); finish("Este dispositivo no tiene voz para leer este libro") }
    }

    private func changed(_ state: PublicationSpeechSynthesizer.State) {
        switch state {
        case .stopped: finish()
        case .paused: playing = false
        case .playing(let u, let range):
            let here = u.locator.href.string
            if sleep == .chapter, let chapter, chapter != here { sleep = .off; self.chapter = here; synthesizer.pause(); return }
            chapter = here
            if !playing {
                playing = true
                MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: book.title, MPMediaItemPropertyArtist: book.authors.joined(separator: ", ")]
            }
            navigator.apply(decorations: [Decoration(id: "frase", locator: u.locator, style: .highlight(tint: UIColor(rgb: 0x8A9A80)))], in: "voz")
            follow(range ?? u.locator)
        }
    }
}

private final class Rater: AVTTSEngineDelegate {
    var rate: Double
    init(rate: Double) { self.rate = rate }
    func avTTSEngine(_ engine: AVTTSEngine, didCreateUtterance u: AVSpeechUtterance) {
        // Apple's scale is not a plain multiple: 0.5 is normal and little above 0.6 is already twice as fast.
        let normal = AVSpeechUtteranceDefaultSpeechRate
        u.rate = rate <= 1 ? normal * Float(0.5 + rate / 2) : normal + Float(rate - 1) * 0.12
    }
}
