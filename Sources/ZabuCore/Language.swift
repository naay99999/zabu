import Foundation

/// The language of the app itself. What the user says is not affected.
public enum Language: String, Sendable, CaseIterable {
    case thai = "th", english = "en"

    /// Read once, so a change applies after reopening the app.
    @TaskLocal public static var current: Language = .best(of: Locale.preferredLanguages)

    /// The first language of the list that Zabu speaks, otherwise English.
    public static func best(of preferred: [String]) -> Language {
        preferred.lazy.compactMap { Language(rawValue: String($0.prefix { $0 != "-" && $0 != "_" })) }.first ?? .english
    }
}

/// A text in both languages, side by side so that neither can be forgotten.
public func L(_ thai: String, _ english: String) -> String {
    Language.current == .thai ? thai : english
}
