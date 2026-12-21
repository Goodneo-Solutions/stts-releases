import Foundation

/// A text-to-speech engine (docs/DESIGN.md T3, T8): the system's (`STtsEngine`) or an app's own (a test's recorder, another
/// engine). Every call is made on the main actor.
///
/// Each engine keeps its own voice, language, rate, pitch, volume, purpose and audio-session switch and gives them with
/// every line, so two engines (sNav's guidance and an app's announcements) never change each other's. The system's
/// engines share the device's one queue: an interrupting line or `stop()` of any of them cuts off what all of them are
/// speaking (and their lines end `.interrupted`).
@MainActor
public protocol STts: AnyObject {
    /// The voices the device has (listing them can take long the first time; done off the main thread).
    func voices() async -> [STtsVoice]

    /// Speaks with `voice` (found by its identifier, else its name and locale) in place of a language set before;
    /// false when the device has no such voice (nothing changes).
    @discardableResult func setVoice(_ voice: STtsVoice) -> Bool

    /// Speaks with the device's voice for `language` (BCP 47) in place of a voice set before; false when it has none
    /// (nothing changes).
    @discardableResult func setLanguage(_ language: String) -> Bool

    /// Speaks `text` and returns its utterance at once (its id for `events`, `done()` for how it ended). `interrupt`:
    /// cuts off what is being spoken and drops what is queued first; otherwise queued behind them. An empty text ends
    /// `.done` at once.
    @discardableResult func utter(_ text: String, interrupt: Bool) -> STtsUtterance

    /// Cuts off what is being spoken and drops what is queued.
    func stop()

    /// Something is being spoken or queued.
    var isSpeaking: Bool { get }

    /// The speed of the lines from now on: 1.0 the platform's normal speed, clamped to 0.5 … 2.0 (`STtsRange`).
    var rate: Double { get set }
    /// The pitch of the lines from now on: 1.0 the voice's own, clamped to 0.5 … 2.0.
    var pitch: Double { get set }
    /// The volume of the lines from now on, 0 … 1 (1, the default: the output's volume as the user set it).
    var volume: Double { get set }
    /// How the lines from now on are played beside other audio; `.navigation` by default.
    var purpose: STtsPurpose { get set }
    /// The audio session for the lines on or off; off by default, so the app's session is left alone. On: before a
    /// line the playback category in the purpose's mode and the session activated; once the last line ended or was cut
    /// off the session is deactivated with `.notifyOthersOnDeactivation`, so music returns to its volume. Turned off, a
    /// session still held is given back. macOS has no audio session.
    var audioSession: Bool { get set }

    /// The events of this engine's lines from now on (a new stream each time; it ends when its consumer stops).
    var events: AsyncStream<STtsEvent> { get }
    /// Calls `handler` with each event of this engine's lines until the subscription is cancelled.
    @discardableResult func onEvent(_ handler: @escaping (STtsEvent) -> Void) -> STtsSubscription
}

public extension STts {
    /// Speaks `text` (`utter` without its utterance): queued behind what is being spoken, or with `interrupt` after
    /// cutting it off.
    func speak(_ text: String, interrupt: Bool = false) { utter(text, interrupt: interrupt) }

    /// `utter` queued behind what is being spoken.
    @discardableResult func utter(_ text: String) -> STtsUtterance { utter(text, interrupt: false) }

    /// Speaks `text` and returns once it ended: `.done`, `.interrupted` or `.error`.
    func speakAndWait(_ text: String, interrupt: Bool = false) async -> STtsState {
        await utter(text, interrupt: interrupt).done()
    }
}

/// An `onEvent` handler, called until `cancel()`.
@MainActor
public final class STtsSubscription {
    private var cancelled: (() -> Void)?
    init(_ cancel: @escaping () -> Void) { cancelled = cancel }
    public func cancel() { cancelled?(); cancelled = nil }
}
