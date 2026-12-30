import Foundation
import CryptoKit

/// A file in a folder the user picked.
nonisolated struct FoundFile: Identifiable, Hashable, Sendable {
    let url: URL
    let relativePath: String
    let bytes: Int64
    let modified: Date?
    var id: URL { url }
    var name: String { url.lastPathComponent }
}

nonisolated struct FolderScanResult: Equatable, Sendable {
    /// Files with the same content. The oldest is kept: it's most likely the original.
    struct Duplicates: Identifiable, Equatable, Sendable {
        let files: [FoundFile]
        var id: URL { files[0].url }
        var kept: FoundFile { files[0] }
        var extras: [FoundFile] { Array(files.dropFirst()) }
        var savedBytes: Int64 { extras.reduce(0) { $0 + $1.bytes } }
    }

    static let largeBytes: Int64 = 100_000_000
    static let oldBytes: Int64 = 5_000_000
    static let oldDays = 365

    var fileCount = 0
    var totalBytes: Int64 = 0
    var duplicates: [Duplicates] = []
    var large: [FoundFile] = []
    /// Not changed for a year, and not already in the lists above.
    var old: [FoundFile] = []

    /// - Parameter hashes: full content hash of every file that shares its size with another.
    init(files: [FoundFile] = [], hashes: [URL: String] = [:], now: Date = .now) {
        fileCount = files.count
        totalBytes = files.reduce(0) { $0 + $1.bytes }
        let hashed = files.compactMap { file in hashes[file.url].map { (file, $0) } }
        duplicates = Dictionary(grouping: hashed) { "\($0.0.bytes)-\($0.1)" }.values
            .filter { $0.count > 1 }
            .map { group in
                Duplicates(files: group.map(\.0).sorted { a, b in
                    (a.modified ?? .distantFuture, a.relativePath) < (b.modified ?? .distantFuture, b.relativePath)
                })
            }
            .sorted { ($0.savedBytes, $0.kept.relativePath) > ($1.savedBytes, $1.kept.relativePath) }
        // An extra copy is listed once, as a duplicate.
        let extras = Set(duplicates.flatMap(\.extras).map(\.url))
        let rest = files.filter { !extras.contains($0.url) }.sorted { ($0.bytes, $0.relativePath) > ($1.bytes, $1.relativePath) }
        large = rest.filter { $0.bytes >= Self.largeBytes }
        old = rest.filter { file in
            guard file.bytes < Self.largeBytes, file.bytes >= Self.oldBytes, let modified = file.modified else { return false }
            return now.timeIntervalSince(modified) > Double(Self.oldDays) * 86_400
        }
    }

    /// The files worth reading in full to find duplicates: those sharing their size with another.
    static func hashCandidates(_ files: [FoundFile], minimumBytes: Int64 = 100_000) -> [FoundFile] {
        Dictionary(grouping: files.filter { $0.bytes >= minimumBytes }, by: \.bytes).values
            .filter { $0.count > 1 }.flatMap { $0 }
    }
}

nonisolated enum FolderScanner {
    /// Lists every file under `folder` that's on this device. Files only in iCloud Drive are left out, so
    /// nothing is downloaded. Packages (Pages documents and so on) and hidden files are skipped.
    static func files(in folder: URL) throws -> [FoundFile] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey,
                                         .ubiquitousItemDownloadingStatusKey]
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys),
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        let root = folder.standardizedFileURL.path
        var files: [FoundFile] = []
        while let url = walker.nextObject() as? URL {
            try Task.checkCancellation()
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                  values.ubiquitousItemDownloadingStatus != .notDownloaded, let size = values.fileSize else { continue }
            let path = url.standardizedFileURL.path
            let relative = path.hasPrefix(root) ? String(path.dropFirst(root.count).drop { $0 == "/" }) : url.lastPathComponent
            files.append(FoundFile(url: url, relativePath: relative, bytes: Int64(size), modified: values.contentModificationDate))
        }
        return files
    }

    /// SHA-256 of the whole file: only files that are the same byte for byte are called duplicates, because
    /// deleting from Files can't be undone.
    static func contentHash(of url: URL) throws -> String {
        var hasher = SHA256()
        try FileHasher.forEachChunk(of: url) { hasher.update(data: $0) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func scan(_ folder: URL, progress: @Sendable (Int, Int) -> Void) throws -> FolderScanResult {
        let files = try files(in: folder)
        let candidates = FolderScanResult.hashCandidates(files)
        var hashes: [URL: String] = [:]
        for (index, file) in candidates.enumerated() {
            try Task.checkCancellation()
            progress(index + 1, candidates.count)
            if let hash = try? contentHash(of: file.url) { hashes[file.url] = hash }
        }
        try Task.checkCancellation()
        return FolderScanResult(files: files, hashes: hashes)
    }
}
