import Foundation

/// Short neutral sentences to let a user hear a voice (a settings screen's "Listen"), in the 14 languages sNav and
/// sPath speak (DESIGN T9; the same sentences on every platform). An app may say its own (`STtsSpeaker.preview`'s
/// `text`).
public enum STtsSamples {
    /// The tags with a sentence, in this order.
    public static let languages = [
        "en-US", "zh-CN", "zh-TW", "de-DE", "es-ES", "fr-FR", "it-IT", "nl-NL", "pt-PT", "sr-Latn", "hu-HU", "pl-PL",
        "sk-SK", "cs-CZ",
    ]

    public static let sentences: [String: String] = [
        "en-US": "Hello, this is how this voice sounds.",
        "zh-CN": "你好，这是这个声音的效果。",
        "zh-TW": "你好，這是這個聲音的效果。",
        "de-DE": "Hallo, so klingt diese Stimme.",
        "es-ES": "Hola, así suena esta voz.",
        "fr-FR": "Bonjour, voici comment sonne cette voix.",
        "it-IT": "Ciao, ecco come suona questa voce.",
        "nl-NL": "Hallo, zo klinkt deze stem.",
        "pt-PT": "Olá, é assim que esta voz soa.",
        "sr-Latn": "Zdravo, ovako zvuči ovaj glas.",
        "hu-HU": "Helló, így szól ez a hang.",
        "pl-PL": "Cześć, tak brzmi ten głos.",
        "sk-SK": "Ahoj, takto znie tento hlas.",
        "cs-CZ": "Ahoj, takhle zní tento hlas.",
    ]

    /// The tag of `sentences` closest to `language` (any BCP 47 tag: `zh-Hant-HK` → `zh-TW`, `pt-BR` → `pt-PT`,
    /// `sr-Cyrl` → `sr-Latn`), nil for a language without one.
    public static func closest(_ language: String) -> String? {
        let t = language.replacingOccurrences(of: "_", with: "-").lowercased()
        if t.hasPrefix("zh") {
            return t.range(of: "hant|-tw|-hk|-mo", options: .regularExpression) != nil ? "zh-TW" : "zh-CN"
        }
        let base = t.split(separator: "-", omittingEmptySubsequences: false).first.map(String.init) ?? t
        if let k = languages.first(where: { $0.lowercased() == t }) { return k }
        return languages.first { $0.lowercased().split(separator: "-").first.map(String.init) == base }
    }

    /// The sentence for `language`, English for a language without one.
    public static func sentence(_ language: String) -> String {
        closest(language).flatMap { sentences[$0] } ?? sentences["en-US"]!
    }
}
