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
    struct Option: Identifiable, Hashable { let id: String; let name: String; let natural: Bool }

    @Published private(set) var playing = false { didSet { if playing != oldValue { showOutside() } } }
    @Published var sleep = Sleep.off { didSet { armTimer() } }
    /// Minutes until it falls silent.
    @Published private(set) var left: Int?
    /// The voices of this device for the language of the book, the best first.
    let options: [Option]
    /// Whether this device has one of the good ones for this language. They are free, but have to be fetched in its Settings.
    var hasNatural: Bool { options.contains(where: \.natural) }
    /// Empty for the best there is. Remembered for each language.
    @Published var chosen: String { didSet { if chosen != oldValue { UserDefaults.standard.set(chosen, forKey: key); synthesizer.config.voiceIdentifier = chosen.isEmpty ? best : chosen; sayAgain() } } }
    var rate: Double { didSet { if rate != oldValue { rater.rate = rate; sayAgain() } } }
    var cover: UIImage? { didSet { showOutside() } }
    var chapterTitle = "" { didSet { if chapterTitle != oldValue { showOutside() } } }
    /// Each sentence, as it starts.
    var onHeard: ((Locator) -> Void)?
    /// It has come to the end of the book by itself: the last sentence.
    var onEnd: ((Locator) -> Void)?
    /// The person asks for the next chapter, or the one before.
    var onChapter: ((Bool) -> Void)?
    /// Something that is the same all through a chapter.
    var chapterOf: ((Locator) -> String)?
    /// How far into the book it is, from 0 to 1.
    private(set) var place: Double?

    private let synthesizer: PublicationSpeechSynthesizer
    private let navigator: EPUBNavigatorViewController
    private let book: Book
    private let rater: Rater
    private let key: String
    private let best: String?
    private let ended: (String?) -> Void
    private var timer: Task<Void, Never>?
    private var starting: Task<Void, Never>?
    private var chapter: String?
    private var sentence: Locator?
    private var following = false
    private var lastMove = Date.distantPast
    private var commands: [(MPRemoteCommand, Any)] = []
    private var watchers: Set<AnyCancellable> = []
    /// Stopped by a call or by another app, to go on afterwards.
    private var interrupted = false
    private var over = false
    /// The last thing asked for was the sentence before.
    private var backwards = false

    init?(publication: Publication, navigator: EPUBNavigatorViewController, book: Book, rate: Double, ended: @escaping (String?) -> Void) {
        let rater = Rater(rate: rate)
        let language = publication.metadata.language ?? Language(code: .bcp47("es"))
        let key = "voz-\(language.removingRegion().code.bcp47)"
        let saved = UserDefaults.standard.string(forKey: key) ?? ""
        guard let s = PublicationSpeechSynthesizer(publication: publication, config: .init(defaultLanguage: language, voiceIdentifier: saved.isEmpty ? nil : saved),
                                                   engineFactory: { AVTTSEngine(delegate: rater) }) else { return nil }
        let spanish = Language.locale
        // Not the toy ones, nor those that sound like a robot when there is anything else.
        let all: [TTSVoice] = s.availableVoices.filterByLanguage(language.removingRegion()).filter { !$0.identifier.contains("speech.synthesis.voice") }
        let plain = all.filter { !$0.identifier.contains(".eloquence.") }
        func rank(_ v: TTSVoice) -> Int { v.identifier.contains(".premium.") ? 0 : v.identifier.contains(".enhanced.") ? 1 : v.identifier.contains(".super-compact.") ? 3 : 2 }
        /// Of two as good, the one that speaks as in the book or, failing that, as on this device.
        let here = [language.code.bcp47, Locale.current.identifier.replacingOccurrences(of: "_", with: "-"), "es-ES"]
        func near(_ v: TTSVoice) -> Int { here.firstIndex(of: v.language.code.bcp47) ?? here.count }
        let voices: [TTSVoice] = (plain.isEmpty ? all : plain).sorted(displayLocale: spanish).enumerated().sorted { (rank($0.element), near($0.element), $0.offset) < (rank($1.element), near($1.element), $1.offset) }.map(\.element)
        let best = voices.first?.identifier
        self.best = best
        options = voices.map { v in
            let region: String = v.language.localizedRegion(in: spanish).map { " (\($0))" } ?? ""
            let grade = [tr(", la mejor"), tr(", mejorada")]
            return Option(id: v.identifier, name: v.name + region + (rank(v) < 2 ? grade[rank(v)] : ""), natural: rank(v) < 2)
        }
        // One that has since been removed from the device would leave the list with nothing ticked.
        chosen = voices.contains { $0.identifier == saved } ? saved : ""
        synthesizer = s; self.navigator = navigator; self.book = book; self.rater = rater; self.rate = rate; self.key = key; self.ended = ended
        super.init()
        if chosen.isEmpty { s.config.voiceIdentifier = best }
        s.delegate = self
        takeControls()
        let center = NotificationCenter.default
        center.publisher(for: AVAudioSession.interruptionNotification).receive(on: DispatchQueue.main).sink { [weak self] n in self?.interruption(n.userInfo ?? [:]) }.store(in: &watchers)
        center.publisher(for: AVAudioSession.routeChangeNotification).receive(on: DispatchQueue.main).sink { [weak self] n in
            // Headphones unplugged: better silence than the whole bus listening along.
            if (n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt) == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                // Nor may it go on by itself, out loud, when the call that had stopped it ends.
                self?.interrupted = false
                self?.synthesizer.pause()
            }
        }.store(in: &watchers)
    }

    private func interruption(_ info: [AnyHashable: Any]) {
        let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init(rawValue:))
        // One may come on top of another, with the voice already silent.
        if type == .began { interrupted = interrupted || playing; synthesizer.pause(); return }
        let options = AVAudioSession.InterruptionOptions(rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
        if type == .ended, interrupted, options.contains(.shouldResume) { synthesizer.resume() }
        interrupted = false
    }

    // MARK: Lock screen, control centre and headphones

    private func takeControls() {
        let center = MPRemoteCommandCenter.shared()
        let list: [(MPRemoteCommand, @MainActor () -> Void)] = [
            (center.playCommand, { [weak self] in self?.interrupted = false; self?.synthesizer.resume() }),
            (center.pauseCommand, { [weak self] in self?.interrupted = false; self?.synthesizer.pause() }),
            (center.togglePlayPauseCommand, { [weak self] in self?.toggle() }),
            (center.nextTrackCommand, { [weak self] in self?.next() }),
            (center.previousTrackCommand, { [weak self] in self?.previous() }),
        ]
        for (command, action) in list {
            command.isEnabled = true
            commands.append((command, command.addTarget { _ in Task { @MainActor in action() }; return .success }))
        }
        // There is no recording to move along in: these would do nothing.
        for c in [center.changePlaybackPositionCommand, center.skipForwardCommand, center.skipBackwardCommand, center.seekForwardCommand, center.seekBackwardCommand] as [MPRemoteCommand] { c.isEnabled = false }
    }
    private func showOutside() {
        guard !over, playing || sentence != nil else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: chapterTitle.isEmpty ? book.title : chapterTitle,
            MPMediaItemPropertyAlbumTitle: book.title,
            MPMediaItemPropertyArtist: book.authors.joined(separator: ", "),
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
            MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
        ]
        if let cover { info[MPMediaItemPropertyArtwork] = Self.artwork(cover) }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
    /// The system asks for the picture from a thread of its own.
    private nonisolated static func artwork(_ i: UIImage) -> MPMediaItemArtwork { MPMediaItemArtwork(boundsSize: i.size) { _ in i } }

    // MARK: Controls

    func start(from l: Locator? = nil) {
        starting?.cancel()
        interrupted = false
        starting = Task {
            var from = l
            if from == nil { from = await navigator.firstVisibleElementLocator() }
            if Task.isCancelled || over { return }
            chapter = nil; backwards = false
            // Without a place it would begin at the cover.
            synthesizer.start(from: from ?? navigator.currentLocation)
        }
    }
    func toggle() {
        interrupted = false
        // Silenced before it said a word, there is nothing for it to go on with.
        if sentence == nil, !playing { start() } else { synthesizer.pauseOrResume() }
    }
    /// Moving by hand to another chapter is not coming to the end of this one.
    func next() { backwards = false; chapter = nil; synthesizer.next() }
    func previous() { backwards = true; chapter = nil; synthesizer.previous() }
    func stop() {
        starting?.cancel()
        synthesizer.stop()
        finish()
    }
    /// Starts the sentence over, so that a change is heard at once.
    private func sayAgain() {
        guard playing else { return }
        synthesizer.pause()
        synthesizer.resume()
    }

    private func armTimer() {
        timer?.cancel()
        guard case .minutes(let n) = sleep else { left = nil; return }
        let end = Date().addingTimeInterval(Double(n) * 60)
        left = n
        timer = Task { [weak self] in
            // By the clock, and not by counting minutes: with the app asleep they would come out longer.
            while case let rest = end.timeIntervalSinceNow, rest > 0 {
                self?.left = Int((rest / 60).rounded(.up))
                let minute = rest.truncatingRemainder(dividingBy: 60)
                try? await Task.sleep(for: .seconds(minute < 0.5 ? min(rest, 60) : minute))
                if Task.isCancelled { return }
            }
            // Nor may it go on by itself when a call that had stopped it ends.
            self?.interrupted = false
            self?.synthesizer.pause(); self?.sleep = .off
        }
    }

    private func finish(_ problem: String? = nil) {
        guard !over else { return }
        over = true
        timer?.cancel()
        watchers = []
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
        Task { @MainActor in s.delegate = nil; s.stop(); finish(tr("Este dispositivo no tiene voz para leer este libro")) }
    }

    private func changed(_ state: PublicationSpeechSynthesizer.State) {
        guard !over else { return }
        switch state {
        case .stopped:
            // There is nothing before the first sentence: it is said again, instead of falling silent and going away.
            if backwards, let sentence { start(from: sentence); return }
            if let sentence { onEnd?(sentence) }
            finish()
        case .paused: playing = false
        case .playing(let u, let range):
            let here = chapterOf?(u.locator) ?? u.locator.href.string
            if sleep == .chapter, let chapter, chapter != here { sleep = .off; self.chapter = here; synthesizer.pause(); return }
            chapter = here
            if sentence != u.locator {
                sentence = u.locator; backwards = false
                place = u.locator.locations.totalProgression ?? place
                onHeard?(u.locator)
                navigator.apply(decorations: [Decoration(id: "frase", locator: u.locator, style: .highlight(tint: UIColor(rgb: 0x8A9A80)))], in: "voz")
            }
            playing = true
            follow(range ?? u.locator)
        }
    }
}

private final class Rater: AVTTSEngineDelegate {
    var rate: Double
    init(rate: Double) { self.rate = rate }
    func avTTSEngine(_ engine: AVTTSEngine, didCreateUtterance u: AVSpeechUtterance) {
        // A breath between sentences.
        u.postUtteranceDelay = 0.12
        // Apple's scale is not a plain multiple: 0.5 is normal and little above 0.6 is already twice as fast.
        let normal = AVSpeechUtteranceDefaultSpeechRate
        u.rate = rate <= 1 ? normal * Float(0.5 + rate / 2) : normal + Float(rate - 1) * 0.12
    }
}
