import Foundation
import AVFoundation

/// Something AVPlayer can play, plus whatever must stay alive while it plays
/// (AVAssetResourceLoader only keeps a weak reference to its delegate).
struct PlayableMedia {
    let asset: AVURLAsset
    let retainedObjects: [AnyObject]
}

/// One connected cloud account. Each provider adapts its own REST API to this interface,
/// so the transfer engine, player and gallery never care where a video lives.
protocol CloudProvider: AnyObject {
    var kind: ProviderKind { get }
    var account: AccountKey { get }
    var checksumKind: ChecksumKind { get }

    func fetchIdentity() async throws -> AccountIdentity
    func fetchQuota() async throws -> StorageQuota

    /// Uploads with a resumable, chunked upload, reading the source in order. `progress` reports total bytes sent.
    func upload(source: UploadSource, metadata: UploadMetadata, progress: @escaping (Int64) -> Void) async throws -> RemoteFile
    func fileInfo(for file: RemoteFile) async throws -> RemoteFile
    func download(_ file: RemoteFile, to destination: URL) async throws
    func delete(_ file: RemoteFile) async throws
    func playableMedia(for file: RemoteFile, filename: String) async throws -> PlayableMedia

    /// Creates a view-only link anyone can open, without signing in.
    func createShareLink(for file: RemoteFile) async throws -> ShareLinkInfo
    func removeShareLink(permissionID: String, for file: RemoteFile) async throws

    func readManifest() async throws -> CatalogManifest?
    func writeManifest(_ manifest: CatalogManifest) async throws
}

/// Errors any provider may throw that the UI explains specially.
enum CloudProviderError: LocalizedError {
    case notEnoughSpace
    case uploadIncomplete
    case missingDownloadURL

    var errorDescription: String? {
        switch self {
        case .notEnoughSpace: String(localized: "Not enough free space in your connected clouds.")
        case .uploadIncomplete: String(localized: "The upload didn't finish. It will be retried.")
        case .missingDownloadURL: String(localized: "The cloud didn't provide a playable link.")
        }
    }
}
