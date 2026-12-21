import Foundation

/// The clearest voice for a language (product owner, from sNav's N15: always the clearest voice, never the first one
/// listed). The same rules and the same scores on every sTTS platform (the Flutter plugin's `scoreVoice` /
/// `chooseVoice` / `rankVoices`): the voice must speak the language (Chinese by its script, Taiwan's by traditional
/// voices); the language's own region first (European Portuguese before Brazilian); the higher quality; novelty
/// voices and voices whose data is not on the device never. Serbian (`sr-Latn`, Latin script) is read by a Croatian
/// voice when the device has no Serbian one — never by a voice of another language.
public enum STtsVoices {
    static let novelty: [String] = [
        "albert", "bad news", "bahh", "bells", "boing", "bubbles", "cellos", "good news", "jester", "organ", "superstar",
        "trinoids", "whisper", "wobble", "zarvox", "junior", "ralph", "fred", "kathy", "grandma", "grandpa", "eddy", "flo",
        "reed", "rocko", "sandy", "shelley",
    ]

    static func norm(_ tag: String) -> String { tag.lowercased().replacingOccurrences(of: "_", with: "-") }

    /// The system language `language` is spoken in, lower case (`sr-Latn` by a Serbian voice: `sr`).
    public static func speechLanguage(_ language: String) -> String {
        let l = norm(language)
        return l == "sr-latn" ? "sr" : l
    }

    static func matches(_ s: String, _ pattern: String) -> Bool {
        s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A voice's score for `language` (higher is clearer), nil for a voice never to use. `allowNetwork` false: voices
    /// that need the network never.
    public static func score(_ voice: STtsVoice, for language: String, allowNetwork: Bool = true) -> Int? {
        let name = voice.name
        let lower = name.lowercased()
        if novelty.contains(where: { lower == $0 || lower.hasPrefix($0 + " ") || lower.hasPrefix($0 + " (") }) { return nil }
        if voice.features.contains("notInstalled") || voice.features.contains("novelty") || voice.features.contains("personal") { return nil }
        if !allowNetwork, voice.networkRequired { return nil }
        let wanted = speechLanguage(language)
        let lang = norm(voice.locale)
        let base = wanted.split(separator: "-", omittingEmptySubsequences: false).first.map(String.init) ?? wanted
        let langBase = lang.split(separator: "-", omittingEmptySubsequences: false).first.map(String.init) ?? lang
        if langBase != base, !(base == "zh" && lang.hasPrefix("cmn")) { return nil }
        // Chinese: the script of the texts decides (simplified for zh-CN, traditional for zh-TW); Hong Kong / Macao
        // voices speak Cantonese, so they come last for Taiwan's texts.
        let traditional = matches(lang, "(tw|hk|mo|hant)")
        if wanted == "zh-cn", traditional { return nil }
        if wanted == "zh-tw", !traditional, !lower.contains("taiwan") { return nil }
        // The region first (the language's own, then a voice without one, then any other; Brazilian last for European
        // Portuguese, Hong Kong / Macao last for Taiwan), then the quality.
        var region = lang == wanted ? 3 : (lang.split(separator: "-", omittingEmptySubsequences: false).count == 1 ? 2 : 1)
        if wanted == "pt-pt", lang == "pt-br" { region = 0 }
        if wanted == "zh-tw", matches(lang, "(hk|mo)") { region = 0 }
        var q = 0
        switch voice.quality {
        case .veryHigh: q += 120
        case .high: q += 100
        case .low, .veryLow: q -= 20
        case .normal: break
        }
        if matches(name, "natural|neural|premium|enhanced|siri|wavenet") { q += 30 }
        if matches(name, "compact|espeak") { q -= 40 }
        return region * 1000 + q
    }

    /// The clearest of `voices` for `language`, nil when none speaks it (nor, for Serbian, Croatian).
    public static func choose(_ voices: [STtsVoice], for language: String, allowNetwork: Bool = true) -> STtsVoice? {
        rank(voices, for: language, allowNetwork: allowNetwork).first
    }

    /// The voices that may speak `language`, clearest first; for Serbian with no Serbian voice, the Croatian ones. Ties
    /// by name, so the order is stable.
    public static func rank(_ voices: [STtsVoice], for language: String, allowNetwork: Bool = true) -> [STtsVoice] {
        let scored = voices.compactMap { v in score(v, for: language, allowNetwork: allowNetwork).map { (v, $0) } }
        if scored.isEmpty, speechLanguage(language) == "sr" { return rank(voices, for: "hr-HR", allowNetwork: allowNetwork) }
        return scored.sorted { a, b in a.1 != b.1 ? a.1 > b.1 : a.0.name < b.0.name }.map(\.0)
    }
}
