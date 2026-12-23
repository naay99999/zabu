import Foundation

/// The bundled list of common software development terms.
public enum DevVocabulary {
    public static func load() throws -> [VocabularyEntry] {
        guard let url = Bundle.module.url(forResource: "dev-vocabulary", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode([VocabularyEntry].self, from: Data(contentsOf: url))
    }
}
