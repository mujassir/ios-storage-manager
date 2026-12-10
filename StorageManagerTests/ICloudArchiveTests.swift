import Testing
import Foundation
@testable import StorageManager

struct ChecksumAccumulatorTests {
    /// Deterministic bytes that cross Dropbox's 4 MiB block boundary.
    private static let data: Data = {
        Data((0..<(9 * 1024 * 1024 + 123)).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ ($0 >> 7)) })
    }()

    private func accumulate(_ kind: ChecksumKind, pieceSizes: [Int]) -> String {
        var accumulator = ChecksumAccumulator(kind: kind)
        var offset = 0
        var index = 0
        while offset < Self.data.count {
            let size = pieceSizes[index % pieceSizes.count]
            let end = min(Self.data.count, offset + size)
            accumulator.update(Self.data.subdata(in: offset..<end))
            offset = end
            index += 1
        }
        return accumulator.finalize()
    }

    @Test(arguments: [ChecksumKind.md5Hex, .sha1Hex, .quickXorBase64, .dropboxContentHash])
    func oddPiecesMatchWholeFile(kind: ChecksumKind) throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "hash-\(UUID().uuidString)")
        try Self.data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let whole = try FileHasher.checksum(of: url, kind: kind)
        #expect(accumulate(kind, pieceSizes: [1, 7_001, 65_537, 4 * 1024 * 1024 - 3, 333_333]) == whole)
        #expect(accumulate(kind, pieceSizes: [Self.data.count]) == whole)
    }

    @Test func emptyDropboxHashIsHashOfNothing() {
        // No blocks: SHA-256 of an empty list of block hashes.
        #expect(ChecksumAccumulator(kind: .dropboxContentHash).finalize()
                == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }
}

struct SegmentSpoolTests {
    private func makeSpool(size: Int64, segmentSize: Int = 10) throws -> SegmentSpool {
        try SegmentSpool(size: size, checksumKind: .md5Hex,
                         directory: FileManager.default.temporaryDirectory.appending(path: "spool-\(UUID().uuidString)"),
                         segmentSize: segmentSize)
    }

    private func bytes(_ range: Range<Int>) -> Data { Data(range.map { UInt8(truncatingIfNeeded: $0) }) }

    @Test func readsInOrderAcrossSegmentBoundaries() async throws {
        let spool = try makeSpool(size: 35)
        defer { spool.close() }
        spool.append(bytes(0..<3))
        spool.append(bytes(3..<27))
        spool.append(bytes(27..<35))
        spool.finish(error: nil)
        #expect(try await spool.read(offset: 0, length: 8) == bytes(0..<8))
        #expect(try await spool.read(offset: 8, length: 15) == bytes(8..<23))
        #expect(try await spool.read(offset: 23, length: 100) == bytes(23..<35))
        #expect(try await spool.read(offset: 35, length: 8) == Data())
    }

    @Test func waitsForPiecesThatArriveLater() async throws {
        let spool = try makeSpool(size: 30)
        defer { spool.close() }
        let producer = Task.detached {
            for start in stride(from: 0, to: 30, by: 6) {
                try await Task.sleep(for: .milliseconds(20))
                spool.append(Data((start..<start + 6).map { UInt8($0) }))
            }
            spool.finish(error: nil)
        }
        var received = Data()
        while received.count < 30 {
            received += try await spool.read(offset: Int64(received.count), length: 8)
        }
        try await producer.value
        #expect(received == bytes(0..<30))
        var whole = ChecksumAccumulator(kind: .md5Hex)
        whole.update(bytes(0..<30))
        #expect(try await spool.checksum() == whole.finalize())
    }

    @Test func discardsUploadedSegmentsAndCannotRewind() async throws {
        let spool = try makeSpool(size: 40)
        defer { spool.close() }
        spool.append(bytes(0..<40))
        spool.finish(error: nil)
        _ = try await spool.read(offset: 25, length: 5)
        let left = try FileManager.default.contentsOfDirectory(atPath: spool.directory.path).sorted()
        #expect(left == ["seg-2", "seg-3"])
        // Inside a kept segment is fine; before it isn't.
        #expect(try await spool.read(offset: 20, length: 5) == bytes(20..<25))
        await #expect(throws: UploadSourceError.cannotRewind) { try await spool.read(offset: 19, length: 1) }
    }

    @Test func tooManyBytesFailsWithSizeMismatch() async throws {
        let spool = try makeSpool(size: 10)
        defer { spool.close() }
        #expect(spool.append(bytes(0..<8)))
        #expect(!spool.append(bytes(8..<12)))
        await #expect(throws: UploadSourceError.sizeMismatch(expected: 10, actual: 12)) {
            try await spool.read(offset: 0, length: 10)
        }
        // Bytes that did arrive can still be read.
        #expect(try await spool.read(offset: 0, length: 8) == bytes(0..<8))
    }

    @Test func tooFewBytesFailsTheChecksum() async throws {
        let spool = try makeSpool(size: 10)
        defer { spool.close() }
        spool.append(bytes(0..<6))
        spool.finish(error: nil)
        await #expect(throws: UploadSourceError.sizeMismatch(expected: 10, actual: 6)) { try await spool.checksum() }
    }

    @Test func downloadErrorReachesWaitingReader() async throws {
        struct Offline: Error {}
        let spool = try makeSpool(size: 20)
        defer { spool.close() }
        spool.append(bytes(0..<5))
        Task.detached {
            try? await Task.sleep(for: .milliseconds(30))
            spool.finish(error: Offline())
        }
        await #expect(throws: Offline.self) { try await spool.read(offset: 0, length: 10) }
    }

    @Test func closeStopsDownloadAndCancelsReader() async throws {
        let spool = try makeSpool(size: 20)
        let stopped = Flag()
        spool.setStopProducer { stopped.set() }
        let reader = Task { try await spool.read(offset: 0, length: 10) }
        try await Task.sleep(for: .milliseconds(30))
        spool.close()
        await #expect(throws: CancellationError.self) { try await reader.value }
        #expect(stopped.isSet)
        #expect(!FileManager.default.fileExists(atPath: spool.directory.path))
        #expect(!spool.append(bytes(0..<5)))
    }

    @Test func cancellingTheReaderTaskEndsItsWait() async throws {
        let spool = try makeSpool(size: 20)
        defer { spool.close() }
        let reader = Task { try await spool.read(offset: 0, length: 10) }
        try await Task.sleep(for: .milliseconds(30))
        reader.cancel()
        await #expect(throws: CancellationError.self) { try await reader.value }
    }
}

nonisolated private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}

struct ArchiveCopyTests {
    private func entry(isArchiveCopy: Bool?) -> CatalogManifest.Entry {
        CatalogManifest.Entry(
            catalogID: UUID(), originalFilename: "IMG_1.MOV", title: "Beach", placeName: "", keywords: "",
            sizeBytes: 1_000, durationSeconds: 12, pixelWidth: 1920, pixelHeight: 1080, createdAt: nil,
            latitude: nil, longitude: nil, remoteFileID: "abc", remotePath: "Videos/x.mov", checksum: "c", movedAt: .now,
            isArchiveCopy: isArchiveCopy
        )
    }

    @Test func flagSurvivesManifestRoundTrip() throws {
        let manifest = CatalogManifest(updatedAt: .now, entries: [entry(isArchiveCopy: true), entry(isArchiveCopy: nil)])
        let decoded = try CatalogManifest.decode(manifest.encoded())
        #expect(decoded.entries.map(\.isArchiveCopy) == [true, nil])
    }

    @Test func oldManifestWithoutFlagDecodes() throws {
        let json = """
        {"version":1,"updatedAt":"2026-01-01T00:00:00Z","entries":[{"catalogID":"\(UUID().uuidString)",
        "originalFilename":"a.mov","title":"","placeName":"","keywords":"","sizeBytes":1,"durationSeconds":1,
        "pixelWidth":1,"pixelHeight":1,"remoteFileID":"x","remotePath":"y","checksum":"z","movedAt":"2026-01-01T00:00:00Z"}]}
        """
        let decoded = try CatalogManifest.decode(Data(json.utf8))
        #expect(decoded.entries.first?.isArchiveCopy == nil)
    }

    @Test func movedVideoCarriesFlagBothWays() {
        let key = AccountKey(provider: .dropbox, providerUserID: "u")
        let video = MovedVideo(manifestEntry: entry(isArchiveCopy: true), account: key)
        #expect(video.isArchiveCopy)
        #expect(video.manifestEntry.isArchiveCopy == true)
        #expect(MovedVideo(manifestEntry: entry(isArchiveCopy: nil), account: key).manifestEntry.isArchiveCopy == nil)
    }

    @Test func archiveCopiesAreNeverPendingCleanup() {
        let key = AccountKey(provider: .googleDrive, providerUserID: "u")
        let video = MovedVideo(manifestEntry: entry(isArchiveCopy: nil), account: key)
        video.originalAssetIdentifier = "asset"
        video.deletedFromDevice = false
        #expect(video.isPendingCleanup)
        video.isArchiveCopy = true
        #expect(!video.isPendingCleanup)
    }

    @Test func inICloudFilterMatchesOnlyICloudVideos() {
        func video(local: Bool) -> VideoAsset {
            VideoAsset(id: UUID().uuidString, filename: "a.mov", sizeBytes: 1, durationSeconds: 1, pixelWidth: 1,
                       pixelHeight: 1, creationDate: nil, latitude: nil, longitude: nil, isScreenRecording: false,
                       isFavorite: false, isLocallyAvailable: local)
        }
        #expect(VideoFilter.inICloud.matches(video(local: false)))
        #expect(!VideoFilter.inICloud.matches(video(local: true)))
        #expect(VideoFilter(rawValue: "inICloud") == .inICloud)
        #expect(VideoPlace.inICloud.contains(video(local: false)))
        #expect(!VideoPlace.inICloud.contains(video(local: true)))
        #expect(VideoPlace.onPhone.contains(video(local: true)))
        #expect(!VideoPlace.onPhone.contains(video(local: false)))
    }
}
