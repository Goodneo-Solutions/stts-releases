import Foundation

/// Speaks an app's lines in any language with the clearest voice the device has for it (DESIGN T5): the voices are
/// listed once, the clearest for each language chosen once (`STtsVoices.choose`) and used whenever a line is in that
/// language; with no voice for it, the device's voice for the language alone (`STts.setLanguage`); when the device has
/// none either, nothing is said — never a voice of another language (DESIGN T4). `muted` stops it and may change at
/// any time.
///
/// With `audioSession` on (the default), `attach()` sets the `purpose` and turns the engine's audio session on;
/// `detach()` stops and turns it off. Off, the session is the app's.
///
/// Lines are given to the engine in the order of the `say` calls, each once its voice is set (the first line of a
/// language waits for the voices to be listed).
@MainActor
public final class STtsSpeaker {
    public let tts: STts
    /// The language of lines said without one (a BCP 47 tag).
    public var language: String
    /// How the lines are played beside other audio; set on the engine by `attach()`.
    public let purpose: STtsPurpose
    /// The speaker turns the engine's audio session on in `attach()` and off in `detach()`.
    public let audioSession: Bool
    /// False: voices that need the network are never chosen.
    public let allowNetworkVoices: Bool

    /// Nothing is spoken while muted. Muting also stops the line being spoken and drops what is queued.
    public var muted: Bool {
        didSet { if muted, !oldValue { tts.stop() } }
    }

    private var listed: [STtsVoice]?
    private var chosen: [String: STtsVoice?] = [:]
    private var preferred: [String: STtsVoice] = [:]
    /// The language whose voice the engine has now (nil: none set yet, or set by someone else).
    private var current: String?
    private var tail: Task<Void, Never>?

    /// `tts`: the engine, the system's (`STtsEngine()`) by default.
    public init(tts: STts? = nil, language: String = "en-US", muted: Bool = false, purpose: STtsPurpose = .navigation,
                audioSession: Bool = true, allowNetworkVoices: Bool = true) {
        self.tts = tts ?? STtsEngine()
        self.language = language
        self.muted = muted
        self.purpose = purpose
        self.audioSession = audioSession
        self.allowNetworkVoices = allowNetworkVoices
    }

    /// Sets `purpose` on the engine and, with `audioSession`, the engine's audio session on.
    public func attach() {
        tts.purpose = purpose
        if audioSession { tts.audioSession = true }
    }

    /// Stops and, with `audioSession`, turns the engine's audio session off.
    public func detach() {
        tts.stop()
        if audioSession { tts.audioSession = false }
    }

    /// Speaks `text` in `language` (the speaker's `language` by default). `interrupt`: cuts off what is being spoken
    /// and queued; otherwise queued behind it. The task's value is the utterance, nil (nothing spoken) when muted,
    /// `text` is empty or the device has no voice for the language.
    @discardableResult
    public func say(_ text: String, language: String? = nil, interrupt: Bool = false) -> Task<STtsUtterance?, Never> {
        let lang = language ?? self.language
        guard !muted, !text.isEmpty else { return Task { nil } }
        return serial { [self] in
            guard await useVoice(for: lang), !muted else { return nil }
            return tts.utter(text, interrupt: interrupt)
        }
    }

    /// `say`, and returns once the line ended (nil: nothing spoken).
    public func sayAndWait(_ text: String, language: String? = nil, interrupt: Bool = false) async -> STtsState? {
        guard let u = await say(text, language: language, interrupt: interrupt).value else { return nil }
        return await u.done()
    }

    /// Lets the user hear `language`'s voice — the `voice` given, else the one the speaker uses — saying `text` (by
    /// default `STtsSamples.sentence`); cuts off what is being spoken. Plays even while muted (a settings screen's
    /// "Listen"). The speaker's own voice for the language is unchanged by a `voice` given. Nil (nothing played) when
    /// the device has no voice for `language`.
    @discardableResult
    public func preview(_ language: String, voice: STtsVoice? = nil, text: String? = nil) async -> STtsUtterance? {
        await serial { [self] in
            if let voice {
                current = nil
                if !tts.setVoice(voice), !setLanguage(language) { return nil }
            } else if !(await useVoice(for: language)) {
                return nil
            }
            return tts.utter(text ?? STtsSamples.sentence(language), interrupt: true)
        }.value
    }

    /// Chooses the voice for `language` ahead of its first line (listing the voices can take long the first time).
    public func prepare(_ language: String) async {
        _ = await choose(language)
    }

    /// The voice the speaker uses for `language`: the app's (`preferVoice`), else the clearest; nil when none was
    /// chosen yet (`prepare`) or the device has none.
    public func voiceFor(_ language: String) -> STtsVoice? { preferred[language] ?? chosen[language] ?? nil }

    /// The voices that may speak `language`, clearest first (a settings screen's list).
    public func voicesFor(_ language: String) async -> [STtsVoice] {
        STtsVoices.rank(await list(), for: language, allowNetwork: allowNetworkVoices)
    }

    /// Uses `voice` (one of `STts.voices()`, the user's choice) for `language` from now on; nil: the clearest again.
    /// The app keeps the choice and passes it again at the next start.
    public func preferVoice(_ language: String, _ voice: STtsVoice?) {
        preferred[language] = voice
        if current == language { current = nil }
    }

    /// Lists the voices again at the next line (voices installed meanwhile).
    public func refreshVoices() {
        listed = nil
        chosen = [:]
        current = nil
    }

    /// Stops what is being spoken and drops the queue.
    public func stop() { tts.stop() }

    /// Runs `f` after the work given before it (the order of the calls).
    private func serial<T>(_ f: @escaping @MainActor () async -> T) -> Task<T, Never> {
        let previous = tail
        let t = Task { @MainActor in
            await previous?.value
            return await f()
        }
        tail = Task { _ = await t.value }
        return t
    }

    private func list() async -> [STtsVoice] {
        if let listed { return listed }
        let v = await tts.voices()
        // An empty list is not kept: an engine still starting lists none yet.
        if !v.isEmpty { listed = v }
        return v
    }

    private func choose(_ language: String) async -> STtsVoice? {
        if let c = chosen[language] { return c }
        let all = await list()
        let v = STtsVoices.choose(all, for: language, allowNetwork: allowNetworkVoices)
        if !all.isEmpty { chosen[language] = .some(v) }
        return v
    }

    /// The clearest voice the device has for `lang` (or the app's); the language alone when none fits or the voice is
    /// refused (Serbian as `sr`). False when the engine has no voice for `lang` either: the line is not said (the
    /// engine may still hold the previous language's voice).
    private func useVoice(for lang: String) async -> Bool {
        if lang == current { return true }
        current = nil
        let voice: STtsVoice?
        if let p = preferred[lang] { voice = p } else { voice = await choose(lang) }
        var ok = false
        if let voice, tts.setVoice(voice) { ok = true } else { ok = setLanguage(lang) }
        if ok, listed != nil || preferred[lang] != nil { current = lang }
        return ok
    }

    private func setLanguage(_ lang: String) -> Bool {
        tts.setLanguage(STtsVoices.speechLanguage(lang) == "sr" ? "sr" : lang)
    }
}
