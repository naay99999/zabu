import NaturalLanguage

public enum ThaiText {
    /// Word tokens as the system's Thai tokenizer sees them. Loanwords are often split into several tokens.
    public static func words(in text: String) -> [Range<String.Index>] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        tokenizer.setLanguage(.thai)
        return tokenizer.tokens(for: text.startIndex..<text.endIndex)
    }

    /// Every index where a word starts or ends, plus both ends of the text.
    public static func wordBoundaries(in text: String) -> Set<String.Index> {
        var boundaries: Set = [text.startIndex, text.endIndex]
        for word in words(in: text) {
            boundaries.insert(word.lowerBound)
            boundaries.insert(word.upperBound)
        }
        return boundaries
    }

    static func isThai(_ scalar: Unicode.Scalar) -> Bool {
        (0x0E00...0x0E7F).contains(scalar.value)
    }

    static func isLatinWord(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar))
    }

    /// Vowels written before the consonant they belong to.
    static func isLeadingVowel(_ scalar: Unicode.Scalar) -> Bool {
        (0x0E40...0x0E44).contains(scalar.value)
    }

    /// Vowels, tone marks and signs that attach to the consonant before them.
    static func continuesSyllable(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0E30...0x0E3A, 0x0E45, 0x0E47...0x0E4E: true
        default: false
        }
    }
}
