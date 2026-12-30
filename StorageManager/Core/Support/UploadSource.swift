import Foundation

/// The bytes a provider uploads: a file on disk, or a video streaming in from iCloud Photos.
/// Providers read it in order, by offset, one chunk at a time. A streamed source can't go back: once a
/// provider asks for an offset, the bytes before it may be gone (`UploadSourceError.cannotRewind`).
nonisolated protocol UploadSource: AnyObject, Sendable {
    /// The exact total size, declared to the provider before the first chunk.
    var size: Int64 { get }

    /// Returns `length` bytes starting at `offset` (fewer only at the end), waiting for them if needed.
    func read(offset: Int64, length: Int) async throws -> Data
}

nonisolated enum UploadSourceError: LocalizedError, Equatable {
    /// A provider asked for bytes that were already uploaded and discarded. The video is started again.
    case cannotRewind
    /// The stream delivered a different number of bytes than the size the upload was started with.
    case sizeMismatch(expected: Int64, actual: Int64)
    /// The stream stopped before all the bytes arrived.
    case streamEnded

    var errorDescription: String? {
        switch self {
        case .cannotRewind: String(localized: "The upload had to start again.")
        case .sizeMismatch: String(localized: "iCloud Photos sent a different file size than expected.")
        case .streamEnded: String(localized: "The download from iCloud Photos stopped before it finished.")
        }
    }
}

/// A file on disk. Reads happen off the caller's actor, so large chunks never block the UI.
nonisolated final class FileUploadSource: UploadSource {
    let url: URL
    let size: Int64

    init(url: URL) throws {
        self.url = url
        size = try FileHasher.fileSize(of: url)
    }

    func read(offset: Int64, length: Int) async throws -> Data {
        let url = url
        return try await Task.detached { try FileHasher.readChunk(of: url, offset: offset, length: length) }.value
    }
}
