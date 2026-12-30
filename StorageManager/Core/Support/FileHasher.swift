import Foundation
import CryptoKit

/// Streams a file from disk and computes the checksum a provider will report, so the upload can be verified.
/// Synchronous and nonisolated: call it from `Task.detached` so large videos never block the UI.
nonisolated enum FileHasher {
    static let chunkSize = 4 * 1024 * 1024

    static func checksum(of url: URL, kind: ChecksumKind) throws -> String {
        var accumulator = ChecksumAccumulator(kind: kind)
        try forEachChunk(of: url) { accumulator.update($0) }
        return accumulator.finalize()
    }

    static func md5Hex(of url: URL) throws -> String { try checksum(of: url, kind: .md5Hex) }
    static func sha1Hex(of url: URL) throws -> String { try checksum(of: url, kind: .sha1Hex) }
    static func quickXorBase64(of url: URL) throws -> String { try checksum(of: url, kind: .quickXorBase64) }
    /// https://www.dropbox.com/developers/reference/content-hash
    static func dropboxContentHash(of url: URL) throws -> String { try checksum(of: url, kind: .dropboxContentHash) }

    static func forEachChunk(of url: URL, _ body: (Data) throws -> Void) throws {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        while true {
            try Task.checkCancellation()
            let chunk = try autoreleasepool { try handle.read(upToCount: chunkSize) } ?? Data()
            if chunk.isEmpty { break }
            try body(chunk)
        }
    }

    /// Reads one slice of a file. Used by chunked uploads.
    static func readChunk(of url: URL, offset: Int64, length: Int) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(offset))
        return try handle.read(upToCount: length) ?? Data()
    }

    static func fileSize(of url: URL) throws -> Int64 {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.size] as? NSNumber)?.int64Value ?? 0
    }
}

/// Computes a provider checksum from pieces of any size, in order. Used for files on disk and for videos
/// streamed from iCloud Photos, which are never whole on the phone.
nonisolated struct ChecksumAccumulator: Sendable {
    private enum State: Sendable {
        case md5(Insecure.MD5)
        case sha1(Insecure.SHA1)
        case quickXor(QuickXorHash)
        /// SHA-256 of each 4 MiB block, then SHA-256 of the block hashes.
        case dropbox(blockHashes: SHA256, block: SHA256, blockFill: Int)
    }

    static let dropboxBlockSize = 4 * 1024 * 1024

    let kind: ChecksumKind
    private var state: State
    private(set) var byteCount: Int64 = 0

    init(kind: ChecksumKind) {
        self.kind = kind
        state = switch kind {
        case .md5Hex: .md5(Insecure.MD5())
        case .sha1Hex: .sha1(Insecure.SHA1())
        case .quickXorBase64: .quickXor(QuickXorHash())
        case .dropboxContentHash: .dropbox(blockHashes: SHA256(), block: SHA256(), blockFill: 0)
        }
    }

    mutating func update(_ data: Data) {
        guard !data.isEmpty else { return }
        byteCount += Int64(data.count)
        switch state {
        case .md5(var hasher):
            hasher.update(data: data)
            state = .md5(hasher)
        case .sha1(var hasher):
            hasher.update(data: data)
            state = .sha1(hasher)
        case .quickXor(var hasher):
            hasher.update(data)
            state = .quickXor(hasher)
        case .dropbox(var blockHashes, var block, var fill):
            var start = data.startIndex
            while start < data.endIndex {
                let take = min(Self.dropboxBlockSize - fill, data.endIndex - start)
                block.update(data: data[start..<(start + take)])
                fill += take
                start += take
                if fill == Self.dropboxBlockSize {
                    blockHashes.update(data: Data(block.finalize()))
                    block = SHA256()
                    fill = 0
                }
            }
            state = .dropbox(blockHashes: blockHashes, block: block, blockFill: fill)
        }
    }

    /// The checksum in the provider's format.
    func finalize() -> String {
        switch state {
        case .md5(let hasher): return Self.hex(hasher.finalize())
        case .sha1(let hasher): return Self.hex(hasher.finalize())
        case .quickXor(let hasher): return hasher.base64Digest()
        case .dropbox(var blockHashes, let block, let fill):
            if fill > 0 { blockHashes.update(data: Data(block.finalize())) }
            return Self.hex(blockHashes.finalize())
        }
    }

    private static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

#if !canImport(ObjectiveC)
// Linux test builds have no autoreleasepool.
nonisolated func autoreleasepool<T>(invoking body: () throws -> T) rethrows -> T { try body() }
#endif
