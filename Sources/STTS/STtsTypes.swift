import Foundation

/// What the speech is for: how it is played beside other audio. The app chooses per engine; navigation is the default
/// (the behaviour of sNav's speech up to 0.2.19). The same two purposes and mappings on every sTTS platform.
public enum STtsPurpose: String, CaseIterable, Sendable {
    /// Turn-by-turn guidance. iOS: the playback category in the `.voicePrompt` mode, other audio lowered and other
    /// apps' spoken audio paused while a line is spoken (`.duckOthers`, `.interruptSpokenAudioAndMixWithOthers`).
    /// Android: usage `USAGE_ASSISTANCE_NAVIGATION_GUIDANCE`, focus `AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK`.
    case navigation
    /// An app's prompt or announcement (a kiosk's instruction, a warehouse pick, "new order"). iOS: the playback
    /// category in the `.default` mode, other audio lowered (`.duckOthers`). Android: usage `USAGE_ASSISTANT`, the same
    /// transient may-duck focus.
    case announcement
}

/// Where an utterance is: `started` at most once, then exactly one of the others.
public enum STtsState: String, Sendable {
    /// The engine began speaking it.
    case started
    /// Spoken to the end (an empty text: at once, never started).
    case done
    /// Cut off while spoken, or dropped from the queue before it was: `stop()`, an interrupting line, a muted speaker.
    case interrupted
    /// The engine could not speak it; `STtsEvent.error` says why.
    case error

    /// The utterance is over (every state but `started`).
    public var ended: Bool { self != .started }
}

/// One change of an utterance's state; `id` is `STtsUtterance.id`.
public struct STtsEvent: Equatable, Sendable, CustomStringConvertible {
    public let id: Int
    public let state: STtsState
    /// The reason of an `.error`, else nil.
    public let error: String?

    public init(_ id: Int, _ state: STtsState, error: String? = nil) {
        self.id = id; self.state = state; self.error = error
    }

    public var description: String { "STtsEvent(\(id), \(state.rawValue)\(error.map { ", \($0)" } ?? ""))" }
}

/// A voice's quality, one scale for every platform: Android's `Voice.QUALITY_*` (very low … very high); Apple's
/// `default` is `normal`, `enhanced` is `high`, `premium` is `veryHigh`.
public enum STtsVoiceQuality: String, Sendable, CaseIterable {
    case veryLow = "very low", low, normal, high, veryHigh = "very high"
}

/// A voice of the device.
public struct STtsVoice: Equatable, Hashable, Sendable {
    /// What `setVoice` finds it by (Apple: `AVSpeechSynthesisVoice.identifier`; Android: the voice's name).
    public var identifier: String
    public var name: String
    /// BCP 47 (`en-US`, `zh-CN`, `sr-Latn-RS`).
    public var locale: String
    public var quality: STtsVoiceQuality
    /// Spoken by the engine's server (Android).
    public var networkRequired: Bool
    /// Android's latency figure, nil elsewhere.
    public var latency: Int?
    /// Platform features: `notInstalled` (Android: data not on the device), `novelty` and `personal` (Apple's voice
    /// traits).
    public var features: Set<String>

    public init(identifier: String, name: String, locale: String, quality: STtsVoiceQuality = .normal,
                networkRequired: Bool = false, latency: Int? = nil, features: Set<String> = []) {
        self.identifier = identifier; self.name = name; self.locale = locale; self.quality = quality
        self.networkRequired = networkRequired; self.latency = latency; self.features = features
    }
}

/// The ranges of the settings: 1.0 is the platform's normal speed and the voice's own pitch; values outside are
/// clamped, NaN is the normal value.
public enum STtsRange {
    public static let minRate = 0.5, normalRate = 1.0, maxRate = 2.0
    public static let minPitch = 0.5, normalPitch = 1.0, maxPitch = 2.0

    public static func clampRate(_ r: Double) -> Double { r.isNaN ? normalRate : min(max(r, minRate), maxRate) }
    public static func clampPitch(_ p: Double) -> Double { p.isNaN ? normalPitch : min(max(p, minPitch), maxPitch) }
    public static func clampVolume(_ v: Double) -> Double { v.isNaN ? 1 : min(max(v, 0), 1) }

    /// `AVSpeechUtterance.rate` of an sTTS rate: 1.0 the system's default (0.5), 0.5 half of it, 2.0 the fastest (1.0);
    /// linear between.
    public static func appleRate(_ rate: Double, defaultRate: Double = 0.5, maximumRate: Double = 1.0) -> Float {
        let r = clampRate(rate)
        if r <= 1 { return Float(defaultRate * r) }
        return Float(defaultRate + (maximumRate - defaultRate) * (r - 1) / (maxRate - 1))
    }
}
