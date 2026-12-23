/// Text shown while the user is still speaking. It can change until they finish.
public struct LiveText: Sendable, Equatable {
    /// Came out the same twice in a row.
    public private(set) var settled: String
    /// Likely to change.
    public private(set) var tentative: String

    public init(settled: String = "", tentative: String = "") {
        self.settled = settled
        self.tentative = tentative
    }

    public var isEmpty: Bool { settled.isEmpty && tentative.isEmpty }

    /// Takes the whole text heard so far.
    public mutating func update(_ text: String) {
        // Comparing characters, not code points, keeps Thai vowels and tone marks with their consonant.
        let same = zip(settled + tentative, text).prefix { $0 == $1 }.count
        settled = String(text.prefix(same))
        tentative = String(text.dropFirst(same))
    }
}
