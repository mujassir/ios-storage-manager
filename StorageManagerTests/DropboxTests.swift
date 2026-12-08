import Foundation
import CryptoKit
import Testing
@testable import StorageManager

struct DropboxTests {
    private func temporaryFile(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "dropbox-\(UUID().uuidString).bin")
        try data.write(to: url)
        return url
    }

    private func hex(_ digest: some Sequence<UInt8>) -> String { digest.map { String(format: "%02x", $0) }.joined() }

    @Test func contentHashOfOneBlockIsHashOfBlockHash() throws {
        let data = Data("hello dropbox".utf8)
        let url = try temporaryFile(data)
        defer { try? FileManager.default.removeItem(at: url) }
        let expected = hex(SHA256.hash(data: Data(SHA256.hash(data: data))))
        #expect(try FileHasher.dropboxContentHash(of: url) == expected)
    }

    @Test func contentHashSplitsIntoFourMiBBlocks() throws {
        let block = 4 * 1024 * 1024
        let data = Data((0..<(block + 10)).map { UInt8(truncatingIfNeeded: $0) })
        let url = try temporaryFile(data)
        defer { try? FileManager.default.removeItem(at: url) }
        var outer = SHA256()
        outer.update(data: Data(SHA256.hash(data: data.prefix(block))))
        outer.update(data: Data(SHA256.hash(data: data.suffix(10))))
        #expect(try FileHasher.dropboxContentHash(of: url) == hex(outer.finalize()))
    }

    @Test func headerArgumentEscapesNonASCII() throws {
        let header = try DropboxProvider.headerJSON(["path": "/Videos/São Paulo 🎥.mov"])
        let isASCII = header.unicodeScalars.allSatisfy(\.isASCII)
        let hasAccent = header.range(of: "S\\u00e3o") != nil
        let hasEmoji = header.range(of: "\\ud83c\\udfa5") != nil
        #expect(isASCII)
        #expect(hasAccent)
        #expect(hasEmoji)
    }

    @Test func pathsAreRelativeToTheAppFolder() {
        #expect(DropboxProvider.path("Videos/2024/2024-07", "clip.mov") == "/Videos/2024/2024-07/clip.mov")
        #expect(DropboxProvider.path("", "index.json") == "/index.json")
    }
}
