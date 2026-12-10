import Foundation
import os

/// Holds a video that streams in from iCloud Photos until a provider has uploaded it.
///
/// Pieces are appended in order (`append`) into 8 MiB segment files on disk while the checksum is computed
/// on the fly, so the video is never whole in memory and, when the upload keeps up, never whole on disk.
/// A provider reads by offset (`read`); segments that end before the offset it asks for are deleted,
/// because providers only ask for bytes after what their server has confirmed. PhotoKit can't be paused,
/// so when the download is faster than the upload the difference waits here: the worst case is about the
/// whole video.
nonisolated final class SegmentSpool: UploadSource, @unchecked Sendable {
    static let defaultSegmentSize = 8 * 1024 * 1024
    private static let log = Logger(subsystem: "Offload", category: "ICloudStream")

    let size: Int64
    let directory: URL
    private let segmentSize: Int64

    private enum Need {
        case bytes(Int64)
        case finished
    }

    private struct Waiter {
        let need: Need
        let continuation: CheckedContinuation<Void, Error>
    }

    private let lock = NSLock()
    private var received: Int64 = 0
    /// Bytes below this offset were uploaded and their segments deleted. Always a whole number of segments.
    private var discardedBelow: Int64 = 0
    private var accumulator: ChecksumAccumulator
    private var writeHandle: FileHandle?
    private var writeSegment = -1
    private var isFinished = false
    private var failure: Error?
    private var isClosed = false
    private var waiters: [UUID: Waiter] = [:]
    private var stopProducer: (@Sendable () -> Void)?
    private(set) var peakSpillBytes: Int64 = 0

    init(size: Int64, checksumKind: ChecksumKind, directory: URL, segmentSize: Int = SegmentSpool.defaultSegmentSize) throws {
        precondition(segmentSize > 0)
        self.size = size
        self.directory = directory
        self.segmentSize = Int64(segmentSize)
        accumulator = ChecksumAccumulator(kind: checksumKind)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    /// Called to stop the download when the spool is closed or the stream sends too many bytes.
    func setStopProducer(_ stop: @escaping @Sendable () -> Void) {
        let stopNow = lock.withLock {
            stopProducer = stop
            return isClosed || failure != nil
        }
        if stopNow { stop() }
    }

    // MARK: Producer

    /// Appends the next piece. Returns false when the spool takes no more (closed, failed, or too many bytes).
    @discardableResult
    func append(_ data: Data) -> Bool {
        var resumed: [(Waiter, Error?)] = []
        var stop: (@Sendable () -> Void)?
        let accepted: Bool = lock.withLock {
            guard !isClosed, !isFinished, failure == nil else { return false }
            guard received + Int64(data.count) <= size else {
                resumed = failLocked(UploadSourceError.sizeMismatch(expected: size, actual: received + Int64(data.count)))
                stop = stopProducer
                return false
            }
            do {
                try writeLocked(data)
            } catch {
                resumed = failLocked(error)
                stop = stopProducer
                return false
            }
            accumulator.update(data)
            received += Int64(data.count)
            peakSpillBytes = max(peakSpillBytes, received - discardedBelow)
            resumed = takeSatisfiedLocked()
            return true
        }
        resume(resumed)
        stop?()
        return accepted
    }

    /// The download ended, with an error or without one.
    func finish(error: Error?) {
        let resumed: [(Waiter, Error?)] = lock.withLock {
            guard !isClosed, !isFinished, failure == nil else { return [] }
            try? writeHandle?.close()
            writeHandle = nil
            if let error { return failLocked(error) }
            guard received == size else {
                return failLocked(UploadSourceError.sizeMismatch(expected: size, actual: received))
            }
            isFinished = true
            Self.log.info("Stream finished: \(self.size) bytes, peak on disk \(self.peakSpillBytes) bytes")
            return takeSatisfiedLocked()
        }
        resume(resumed)
    }

    private func writeLocked(_ data: Data) throws {
        var start = data.startIndex
        var position = received
        while start < data.endIndex {
            let segment = Int(position / segmentSize)
            if segment != writeSegment {
                try writeHandle?.close()
                let url = segmentURL(segment)
                FileManager.default.createFile(atPath: url.path, contents: nil)
                writeHandle = try FileHandle(forWritingTo: url)
                writeSegment = segment
            }
            let room = Int(Int64(segment + 1) * segmentSize - position)
            let take = min(room, data.endIndex - start)
            try writeHandle?.write(contentsOf: data[start..<(start + take)])
            start += take
            position += Int64(take)
        }
    }

    // MARK: Consumer

    func read(offset: Int64, length: Int) async throws -> Data {
        let end = min(offset + Int64(max(0, length)), size)
        let url: URL = try lock.withLock {
            if isClosed { throw CancellationError() }
            if offset < discardedBelow { throw UploadSourceError.cannotRewind }
            discardLocked(below: offset)
            return directory
        }
        guard end > offset else { return Data() }
        try await wait(for: .bytes(end))
        let segmentSize = segmentSize
        return try await Task.detached {
            try Self.readSegments(in: url, from: offset, to: end, segmentSize: segmentSize)
        }.value
    }

    /// The checksum of every byte, once the download has finished. Throws if it failed or the size was wrong.
    func checksum() async throws -> String {
        try await wait(for: .finished)
        return lock.withLock { accumulator.finalize() }
    }

    /// Stops the download if it's still running, fails anything waiting and deletes the segment files.
    func close() {
        let (pending, stop): ([Waiter], (@Sendable () -> Void)?) = lock.withLock {
            guard !isClosed else { return ([], nil) }
            isClosed = true
            try? writeHandle?.close()
            writeHandle = nil
            let pending = Array(waiters.values)
            waiters = [:]
            Self.log.info("Stream closed after \(self.received) of \(self.size) bytes, peak on disk \(self.peakSpillBytes) bytes")
            return (pending, isFinished || failure != nil ? nil : stopProducer)
        }
        stop?()
        for waiter in pending { waiter.continuation.resume(throwing: CancellationError()) }
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: Waiting

    private func wait(for need: Need) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let outcome: Result<Void, Error>? = lock.withLock {
                    if Task.isCancelled { return .failure(CancellationError()) }
                    if isClosed { return .failure(CancellationError()) }
                    if isSatisfiedLocked(need) { return .success(()) }
                    if let failure { return .failure(failure) }
                    waiters[id] = Waiter(need: need, continuation: continuation)
                    return nil
                }
                if let outcome { continuation.resume(with: outcome) }
            }
        } onCancel: {
            let waiter = lock.withLock { waiters.removeValue(forKey: id) }
            waiter?.continuation.resume(throwing: CancellationError())
        }
    }

    private func isSatisfiedLocked(_ need: Need) -> Bool {
        switch need {
        case .bytes(let end): received >= end
        case .finished: isFinished
        }
    }

    private func takeSatisfiedLocked() -> [(Waiter, Error?)] {
        let ready = waiters.filter { isSatisfiedLocked($0.value.need) }
        for id in ready.keys { waiters.removeValue(forKey: id) }
        return ready.values.map { ($0, nil) }
    }

    /// Records the failure. Readers whose bytes already arrived still get them; everyone else gets the error.
    private func failLocked(_ error: Error) -> [(Waiter, Error?)] {
        failure = error
        try? writeHandle?.close()
        writeHandle = nil
        let all = waiters
        waiters = [:]
        return all.values.map { ($0, isSatisfiedLocked($0.need) ? nil : error) }
    }

    private func resume(_ waiters: [(Waiter, Error?)]) {
        for (waiter, error) in waiters {
            if let error { waiter.continuation.resume(throwing: error) } else { waiter.continuation.resume() }
        }
    }

    // MARK: Segments

    /// Deletes whole segments that end at or before `offset` (and only ones that are complete).
    private func discardLocked(below offset: Int64) {
        let floor = (min(offset, received) / segmentSize) * segmentSize
        guard floor > discardedBelow else { return }
        for segment in Int(discardedBelow / segmentSize)..<Int(floor / segmentSize) {
            try? FileManager.default.removeItem(at: segmentURL(segment))
        }
        discardedBelow = floor
    }

    private func segmentURL(_ index: Int) -> URL {
        Self.segmentURL(index, in: directory)
    }

    private static func segmentURL(_ index: Int, in directory: URL) -> URL {
        directory.appending(path: "seg-\(index)")
    }

    private static func readSegments(in directory: URL, from offset: Int64, to end: Int64, segmentSize: Int64) throws -> Data {
        var data = Data(capacity: Int(end - offset))
        var position = offset
        while position < end {
            let segment = Int(position / segmentSize)
            let segmentEnd = min(Int64(segment + 1) * segmentSize, end)
            let handle = try FileHandle(forReadingFrom: segmentURL(segment, in: directory))
            defer { try? handle.close() }
            try handle.seek(toOffset: UInt64(position - Int64(segment) * segmentSize))
            let wanted = Int(segmentEnd - position)
            guard let chunk = try handle.read(upToCount: wanted), chunk.count == wanted else {
                throw UploadSourceError.streamEnded
            }
            data.append(chunk)
            position = segmentEnd
        }
        return data
    }
}
