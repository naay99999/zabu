import Foundation

/// A two-dimensional float32 NumPy file, memory-mapped so only the rows in use are read.
public struct NpyArray: Sendable {
    public let shape: [Int]
    private let data: Data
    private let offset: Int

    public init(url: URL) throws {
        let data = try Data(contentsOf: url, options: .alwaysMapped)
        guard data.count > 10, data.prefix(6) == Data([0x93]) + Data("NUMPY".utf8), data[6] == 1 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        offset = 10 + Int(data[8]) + Int(data[9]) << 8
        guard data.count >= offset else { throw CocoaError(.fileReadCorruptFile) }
        let header = String(decoding: data[10..<offset], as: UTF8.self)
        guard header.contains("'<f4'"), header.contains("'fortran_order': False"),
              let match = header.firstMatch(of: /'shape': \((\d+), (\d+)\)/),
              let rows = Int(match.1), let columns = Int(match.2),
              data.count >= offset + rows * columns * 4
        else { throw CocoaError(.fileReadCorruptFile) }
        shape = [rows, columns]
        self.data = data
    }

    public func row(_ index: Int) -> [Float] {
        precondition((0..<shape[0]).contains(index))
        let start = offset + index * shape[1] * 4
        return data.withUnsafeBytes { raw in
            (0..<shape[1]).map { raw.loadUnaligned(fromByteOffset: start + $0 * 4, as: Float.self) }
        }
    }
}
