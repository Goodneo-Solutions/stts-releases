import AVFoundation
import Foundation

/// The system's text-to-speech (`AVSpeechSynthesizer`) as an `STts`. Every `STtsEngine` of the app shares one
/// synthesizer and its queue (see `STts`); the settings are each engine's own and go with each line.
@MainActor
public final class STtsEngine: STts {
    let hub: SpeechHub
    let tracker = UtteranceTracker()
    private var voiceIdentifier: String?
    private var language: String?

    public init() { hub = .shared }
    init(hub: SpeechHub) { self.hub = hub }

    public var rate: Double = STtsRange.normalRate {
        didSet { rate = STtsRange.clampRate(rate) }
    }
    public var pitch: Double = STtsRange.normalPitch {
        didSet { pitch = STtsRange.clampPitch(pitch) }
    }
    public var volume: Double = 1 {
        didSet { volume = STtsRange.clampVolume(volume) }
    }
    public var purpose: STtsPurpose = .navigation
    public var audioSession = false {
        didSet { if oldValue, !audioSession { hub.release(from: self) } }
    }

    public func voices() async -> [STtsVoice] { await hub.backend.voices() }

    @discardableResult
    public func setVoice(_ voice: STtsVoice) -> Bool {
        guard let id = hub.backend.resolve(voice) else { return false }
        voiceIdentifier = id
        language = nil
        return true
    }

    @discardableResult
    public func setLanguage(_ language: String) -> Bool {
        guard hub.backend.hasLanguage(language) else { return false }
        self.language = language
        voiceIdentifier = nil
        return true
    }

    @discardableResult
    public func utter(_ text: String, interrupt: Bool) -> STtsUtterance {
        let u = tracker.add(text)
        if text.isEmpty {
            if interrupt { hub.stop() }
            tracker.report(u.id, .done)
            return u
        }
        let line = SpeechLine(id: u.id, text: text, voiceIdentifier: voiceIdentifier, language: language, rate: rate,
                              pitch: pitch, volume: volume)
        hub.speak(line, owner: self, purpose: purpose, audioSession: audioSession, interrupt: interrupt)
        return u
    }

    public func stop() { hub.stop() }

    public var isSpeaking: Bool { hub.isSpeaking }

    public var events: AsyncStream<STtsEvent> { tracker.stream() }

    @discardableResult
    public func onEvent(_ handler: @escaping (STtsEvent) -> Void) -> STtsSubscription {
        let k = tracker.subscribe(handler)
        return STtsSubscription { [weak self] in self?.tracker.unsubscribe(k) }
    }
}

/// `AVSpeechSynthesizer`.
@MainActor
final class SystemSpeechBackend: NSObject, SpeechBackend, AVSpeechSynthesizerDelegate {
    var report: ((Int, STtsState, String?) -> Void)?
    private let synthesizer = AVSpeechSynthesizer()
    private var ids: [ObjectIdentifier: Int] = [:]

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func speak(_ line: SpeechLine) {
        let u = AVSpeechUtterance(string: line.text)
        if let id = line.voiceIdentifier {
            u.voice = AVSpeechSynthesisVoice(identifier: id)
        } else if let l = line.language {
            u.voice = AVSpeechSynthesisVoice(language: l)
        }
        // A setting left at normal is not set at all (DESIGN T6: the lines of sNav 0.2.19).
        if line.rate != STtsRange.normalRate {
            u.rate = STtsRange.appleRate(line.rate, defaultRate: Double(AVSpeechUtteranceDefaultSpeechRate),
                                         maximumRate: Double(AVSpeechUtteranceMaximumSpeechRate))
        }
        if line.pitch != STtsRange.normalPitch { u.pitchMultiplier = Float(line.pitch) }
        if line.volume != 1 { u.volume = Float(line.volume) }
        ids[ObjectIdentifier(u)] = line.id
        synthesizer.speak(u)
    }

    func stopAll() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    var isSpeaking: Bool { synthesizer.isSpeaking }

    func voices() async -> [STtsVoice] {
        await Task.detached(priority: .userInitiated) { AVSpeechSynthesisVoice.speechVoices().map(Self.describe) }.value
    }

    nonisolated static func describe(_ v: AVSpeechSynthesisVoice) -> STtsVoice {
        var q: STtsVoiceQuality = v.quality == .enhanced ? .high : .normal
        if #available(iOS 16.0, macOS 13.0, *), v.quality == .premium { q = .veryHigh }
        var features: Set<String> = []
        if #available(iOS 17.0, macOS 14.0, *) {
            if v.voiceTraits.contains(.isNoveltyVoice) { features.insert("novelty") }
            if v.voiceTraits.contains(.isPersonalVoice) { features.insert("personal") }
        }
        return STtsVoice(identifier: v.identifier, name: v.name, locale: v.language, quality: q, features: features)
    }

    func resolve(_ voice: STtsVoice) -> String? {
        if !voice.identifier.isEmpty, let v = AVSpeechSynthesisVoice(identifier: voice.identifier) { return v.identifier }
        return AVSpeechSynthesisVoice.speechVoices()
            .first { $0.name == voice.name && (voice.locale.isEmpty || $0.language == voice.locale) }?.identifier
    }

    func hasLanguage(_ language: String) -> Bool { AVSpeechSynthesisVoice(language: language) != nil }

    private func reported(_ u: AVSpeechUtterance, _ state: STtsState) {
        let k = ObjectIdentifier(u)
        guard let id = ids[k] else { return }
        if state.ended { ids[k] = nil }
        report?(id, state, nil)
    }

    /// The main queue keeps the reports in the synthesizer's order.
    nonisolated static func onMain(_ f: @escaping @MainActor () -> Void) {
        let f = UncheckedBox(f)
        DispatchQueue.main.async { MainActor.assumeIsolated { f.value() } }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        let u = UncheckedBox(utterance)
        Self.onMain { self.reported(u.value, .started) }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let u = UncheckedBox(utterance)
        Self.onMain { self.reported(u.value, .done) }
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let u = UncheckedBox(utterance)
        Self.onMain { self.reported(u.value, .interrupted) }
    }
}

/// Carries a delegate's argument to the main actor (the synthesizer calls on its own queue).
struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

/// `AVAudioSession` (iOS); nothing on macOS.
@MainActor
final class SystemAudioSession: AudioSessionPort {
    func activate(_ purpose: STtsPurpose) {
        #if os(iOS)
        let s = AVAudioSession.sharedInstance()
        switch purpose {
        case .navigation:
            try? s.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        case .announcement:
            try? s.setCategory(.playback, mode: .default, options: [.duckOthers])
        }
        try? s.setActive(true)
        #endif
    }

    func deactivate() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}
