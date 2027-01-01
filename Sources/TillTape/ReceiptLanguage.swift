import Foundation
import NaturalLanguage

public enum ReceiptLanguageDetector {
    /// The language most of the text is in, or nil when it is not clear.
    ///
    /// - Parameter minimumConfidence: How likely the language has to be, from 0 to 1. A receipt is
    ///   short and full of names, so its most likely language can still be a weak guess.
    public static func dominantLanguageIdentifier(
        from textLines: [String],
        minimumConfidence: Double = 0
    ) -> String? {
        let text =
            textLines
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard
            let language = recognizer.dominantLanguage,
            language != .undetermined,
            minimumConfidence <= 0
                || (recognizer.languageHypotheses(withMaximum: 1)[language] ?? 0)
                    >= minimumConfidence
        else {
            return nil
        }
        return language.rawValue
    }

    public static func localeInstruction(
        for languageIdentifier: String?
    ) -> String {
        guard let languageIdentifier else { return "" }
        let locale = Locale(identifier: languageIdentifier)
        return "The person's locale is \(locale.identifier)."
    }
}

public enum ReceiptRecognitionLanguagePrioritizer {
    public static func prioritize(
        supportedLanguages: [String],
        preferredLanguages: [String]
    ) -> [String] {
        var remaining = supportedLanguages
        var prioritized = [String]()

        for preferredIdentifier in preferredLanguages {
            guard
                let bestIndex = remaining.indices.max(
                    by: {
                        matchScore(
                            supportedIdentifier: remaining[$0],
                            preferredIdentifier: preferredIdentifier
                        )
                            < matchScore(
                                supportedIdentifier: remaining[$1],
                                preferredIdentifier: preferredIdentifier
                            )
                    }
                ),
                matchScore(
                    supportedIdentifier: remaining[bestIndex],
                    preferredIdentifier: preferredIdentifier
                ) > 0
            else {
                continue
            }
            prioritized.append(remaining.remove(at: bestIndex))
        }

        prioritized.append(contentsOf: remaining)
        return prioritized
    }

    private static func matchScore(
        supportedIdentifier: String,
        preferredIdentifier: String
    ) -> Int {
        if normalized(supportedIdentifier)
            == normalized(preferredIdentifier)
        {
            return 4
        }

        let supported = Locale.Language(
            identifier: supportedIdentifier
        )
        let preferred = Locale.Language(
            identifier: preferredIdentifier
        )
        if supported.isEquivalent(to: preferred) {
            return 3
        }
        guard supported.languageCode == preferred.languageCode else {
            return 0
        }
        if inferredScript(for: supportedIdentifier)
            == inferredScript(for: preferredIdentifier)
        {
            return 2
        }
        return 1
    }

    private static func inferredScript(
        for identifier: String
    ) -> Locale.Script? {
        let language = Locale.Language(identifier: identifier)
        return language.script
            ?? Locale.Language(
                identifier: language.maximalIdentifier
            )
            .script
    }

    private static func normalized(_ identifier: String) -> String {
        identifier
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
    }
}
