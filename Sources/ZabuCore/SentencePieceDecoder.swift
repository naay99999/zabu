import Foundation

/// Turns SentencePiece ids back into text. Decoding only; reads the pieces from a `tokenizer.model` file.
public struct SentencePieceDecoder: Sendable {
    private enum Piece: Sendable { case text(String), byte(UInt8), skipped }

    private let pieces: [Piece]

    public init(pieces: [(piece: String, type: Int)]) {
        self.pieces = pieces.map { piece, type in
            switch type {
            case 3: .skipped
            case 6: UInt8(piece.dropFirst(3).dropLast(), radix: 16).map(Piece.byte) ?? .skipped
            default: .text(piece)
            }
        }
    }

    public init(modelData: Data) throws {
        var pieces: [(piece: String, type: Int)] = []
        var model = ProtobufReader(modelData)
        while let field = try model.next() {
            guard field.number == 1, let bytes = field.bytes else { continue }
            var piece = "", type = 1
            var entry = ProtobufReader(bytes)
            while let item = try entry.next() {
                if item.number == 1, let bytes = item.bytes { piece = String(decoding: bytes, as: UTF8.self) }
                if item.number == 3 { type = Int(item.value) }
            }
            pieces.append((piece, type))
        }
        guard !pieces.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        self.init(pieces: pieces)
    }

    /// The text of every piece by id, empty for pieces that are not text.
    public var texts: [String] {
        pieces.map { piece in
            guard case .text(let text) = piece, !(text.hasPrefix("<") && text.hasSuffix(">")) else { return "" }
            return text.replacing("▁", with: " ")
        }
    }

    public func decode(_ ids: [Int]) -> String {
        var bytes: [UInt8] = []
        for id in ids where pieces.indices.contains(id) {
            switch pieces[id] {
            case .text(let text): bytes.append(contentsOf: text.utf8)
            case .byte(let byte): bytes.append(byte)
            case .skipped: break
            }
        }
        let text = String(decoding: bytes, as: UTF8.self).replacing("▁", with: " ")
        return String(text.drop { $0 == " " })
    }
}

private struct ProtobufReader {
    struct Field { let number: Int; let value: UInt64; let bytes: Data? }

    private let data: Data
    private var position: Data.Index

    init(_ data: Data) {
        self.data = data
        position = data.startIndex
    }

    mutating func next() throws -> Field? {
        guard position < data.endIndex else { return nil }
        let key = try varint()
        let number = Int(key >> 3)
        switch key & 7 {
        case 0: return Field(number: number, value: try varint(), bytes: nil)
        case 1: _ = try take(8); return Field(number: number, value: 0, bytes: nil)
        case 5: _ = try take(4); return Field(number: number, value: 0, bytes: nil)
        case 2:
            let length = try varint()
            guard length <= UInt64(data.count) else { throw CocoaError(.fileReadCorruptFile) }
            return Field(number: number, value: 0, bytes: try take(Int(length)))
        default: throw CocoaError(.fileReadCorruptFile)
        }
    }

    private mutating func varint() throws -> UInt64 {
        var result: UInt64 = 0
        for shift in stride(from: UInt64(0), to: 64, by: 7) {
            let byte = try take(1).first!
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return result }
        }
        throw CocoaError(.fileReadCorruptFile)
    }

    private mutating func take(_ count: Int) throws -> Data {
        guard data.distance(from: position, to: data.endIndex) >= count else { throw CocoaError(.fileReadCorruptFile) }
        defer { position += count }
        return data[position..<position + count]
    }
}
