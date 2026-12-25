import Foundation

/// A line as the synthesizer gets it, with the settings of the engine that gave it.
struct SpeechLine: Equatable {
    var id: Int
    var text: String
    var voiceIdentifier: String?
    var language: String?
    var rate: Double
    var pitch: Double
    var volume: Double
}

/// The device's synthesizer as the hub uses it (`SystemSpeechBackend`; a fake in the tests).
@MainActor
protocol SpeechBackend: AnyObject {
    /// Called with `(id, state, error)` as the synthesizer starts, finishes or cancels a line.
    var report: ((Int, STtsState, String?) -> Void)? { get set }
    func speak(_ line: SpeechLine)
    func stopAll()
    var isSpeaking: Bool { get }
    func voices() async -> [STtsVoice]
    /// The identifier of the voice `voice` names (its identifier, else its name and locale), nil when there is none.
    func resolve(_ voice: STtsVoice) -> String?
    func hasLanguage(_ language: String) -> Bool
}

/// The app's audio session as the hub uses it (`SystemAudioSession`; a fake in the tests).
@MainActor
protocol AudioSessionPort: AnyObject {
    /// Sets the purpose's category and mode and activates the session.
    func activate(_ purpose: STtsPurpose)
    /// Deactivates it, other apps told.
    func deactivate()
}

/// What the audio session is to do, decided without the session so it can be checked: activated for a line of an
/// engine with the session on (again when a line of the other purpose starts), given back once no such line is left,
/// and only when sTTS activated it.
struct AudioSessionRule: Equatable {
    /// The purpose the session was activated for by sTTS; nil when sTTS holds none.
    private(set) var held: STtsPurpose?

    /// A line with the session on is given; `idle`: nothing else is open. The purpose to set and activate, if any: each
    /// line given while idle (setting it again is cheap and takes it back after another part of the app changed it),
    /// or the first that wants it; behind another line held, its purpose is set when it starts (`lineStarted`).
    mutating func lineGiven(_ purpose: STtsPurpose, idle: Bool) -> STtsPurpose? {
        guard idle || held == nil else { return nil }
        held = purpose
        return purpose
    }

    /// A line with the session on starts: its purpose when the session is held for the other one.
    mutating func lineStarted(_ purpose: STtsPurpose) -> STtsPurpose? {
        guard held != purpose else { return nil }
        held = purpose
        return purpose
    }

    /// A line ended or was cut off; `remaining`: lines with the session on still open. True: give the session back.
    mutating func lineEnded(remaining: Int) -> Bool {
        guard held != nil, remaining == 0 else { return false }
        held = nil
        return true
    }

    /// An engine turned its session off with no line of another engine needing it: true to give it back now.
    mutating func release() -> Bool {
        guard held != nil else { return false }
        held = nil
        return true
    }
}

/// The one queue every system engine shares: routes the synthesizer's reports to the engine that gave the line and
/// holds the audio session for the lines that want it.
@MainActor
final class SpeechHub {
    static let shared = SpeechHub(backend: SystemSpeechBackend(), session: SystemAudioSession())

    struct Entry {
        weak var owner: STtsEngine?
        let purpose: STtsPurpose
        let audioSession: Bool
    }

    let backend: SpeechBackend
    let session: AudioSessionPort
    private(set) var rule = AudioSessionRule()
    private(set) var open: [Int: Entry] = [:]

    init(backend: SpeechBackend, session: AudioSessionPort) {
        self.backend = backend
        self.session = session
        backend.report = { [weak self] id, state, error in self?.reported(id, state, error) }
    }

    var isSpeaking: Bool { !open.isEmpty || backend.isSpeaking }

    func speak(_ line: SpeechLine, owner: STtsEngine, purpose: STtsPurpose, audioSession: Bool, interrupt: Bool) {
        if interrupt { cutAll() }
        let idle = open.isEmpty
        open[line.id] = Entry(owner: owner, purpose: purpose, audioSession: audioSession)
        if audioSession { STtsBackground.check(purpose) }
        if audioSession, let p = rule.lineGiven(purpose, idle: idle) { session.activate(p) }
        backend.speak(line)
    }

    func stop() {
        cutAll()
        endCheck()
    }

    /// `owner` turned its session off: given back unless a line of another engine still wants it.
    func release(from owner: STtsEngine) {
        if !open.values.contains(where: { $0.audioSession && $0.owner !== owner }), rule.release() { session.deactivate() }
    }

    private func cutAll() {
        let cut = open
        open = [:]
        backend.stopAll()
        for (id, e) in cut.sorted(by: { $0.key < $1.key }) { e.owner?.tracker.report(id, .interrupted) }
    }

    private func reported(_ id: Int, _ state: STtsState, _ error: String?) {
        guard let e = open[id] else { return }
        if state == .started {
            if e.audioSession, let p = rule.lineStarted(e.purpose) { session.activate(p) }
            e.owner?.tracker.report(id, .started)
            return
        }
        open[id] = nil
        e.owner?.tracker.report(id, state, error: error)
        endCheck()
    }

    private func endCheck() {
        if rule.lineEnded(remaining: open.values.filter(\.audioSession).count) { session.deactivate() }
    }
}
