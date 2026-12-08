import Foundation
import AVFoundation

/// Dropbox via the v2 HTTP API.
///
/// The Dropbox app uses "App folder" access, so Offload only sees `Dropbox/Apps/<app name>` and every
/// path here is relative to that folder (`/Videos/2024/2024-07/clip.mov`, `/index.json`).
/// Unlike OneDrive, Dropbox still reports the account's free space to app-folder apps.
final class DropboxProvider: CloudProvider {
    let kind: ProviderKind = .dropbox
    let account: AccountKey
    let checksumKind: ChecksumKind = .dropboxContentHash

    private let http: AuthorizedHTTPClient

    /// Dropbox recommends multiples of 4 MiB; each request may carry up to 150 MiB.
    static let chunkSize = 2 * 4 * 1024 * 1024 // 8 MiB
    private static let api = URL(string: "https://api.dropboxapi.com/2")!
    private static let content = URL(string: "https://content.dropboxapi.com/2")!

    static func oauthConfiguration() throws -> OAuthConfiguration {
        let appKey = AppConfig.dropboxAppKey
        guard !appKey.isEmpty else { throw OAuthError.notConfigured("Dropbox") }
        return OAuthConfiguration(
            authorizeURL: URL(string: "https://www.dropbox.com/oauth2/authorize")!,
            tokenURL: URL(string: "https://api.dropboxapi.com/oauth2/token")!,
            clientID: appKey,
            // Dropbox accepts this scheme for mobile PKCE sign-in without registering it.
            redirectURI: "db-\(appKey)://2/token",
            scopes: ["account_info.read", "files.metadata.read", "files.content.read", "files.content.write",
                     "sharing.read", "sharing.write"],
            extraAuthorizeParameters: [
                // Without this Dropbox issues a 4-hour token and no refresh token.
                "token_access_type": "offline",
                // Dropbox keeps a www.dropbox.com cookie in the auth session. Without this, "Add Dropbox"
                // silently re-authorizes the same account instead of offering sign-in for another one.
                "force_reauthentication": "true",
            ]
        )
    }

    init(account: AccountKey, http: AuthorizedHTTPClient) {
        self.account = account
        self.http = http
    }

    // MARK: Account

    func fetchIdentity() async throws -> AccountIdentity {
        struct Account: Decodable {
            struct Name: Decodable { let display_name: String? }
            let account_id: String; let email: String?; let name: Name?
        }
        let me = try await rpc(Account.self, "users/get_current_account", nil)
        let email = me.email ?? ""
        return AccountIdentity(providerUserID: me.account_id, email: email, displayName: me.name?.display_name ?? email)
    }

    func fetchQuota() async throws -> StorageQuota {
        struct Usage: Decodable {
            struct Allocation: Decodable { let allocated: Int64?; let used: Int64? }
            let used: Int64; let allocation: Allocation
        }
        let usage = try await rpc(Usage.self, "users/get_space_usage", nil)
        // Team accounts share one allocation; `allocation.used` is then the team's usage.
        let used = max(usage.used, usage.allocation.used ?? 0)
        return StorageQuota(totalBytes: usage.allocation.allocated ?? 0, usedBytes: used)
    }

    // MARK: Upload (upload sessions)

    func upload(fileURL: URL, metadata: UploadMetadata, progress: @escaping (Int64) -> Void) async throws -> RemoteFile {
        do {
            return try await uploadSession(fileURL: fileURL, metadata: metadata, progress: progress)
        } catch let error as HTTPError where error.isDropbox("insufficient_space") {
            throw CloudProviderError.notEnoughSpace
        }
    }

    private func uploadSession(fileURL: URL, metadata: UploadMetadata, progress: @escaping (Int64) -> Void) async throws -> RemoteFile {
        let totalSize = try FileHasher.fileSize(of: fileURL)
        struct Started: Decodable { let session_id: String }
        let started = try await withRetry {
            try await self.contentCall(Started.self, "files/upload_session/start", arg: ["close": false], body: Data())
        }
        let sessionID = started.session_id

        var offset: Int64 = 0
        var failures = 0
        while offset < totalSize {
            try Task.checkCancellation()
            await TransferThrottle.waitWhilePaused()
            do {
                let length = Int(min(Int64(Self.chunkSize), totalSize - offset))
                let chunkStart = offset
                let chunk = try await Task.detached { try FileHasher.readChunk(of: fileURL, offset: chunkStart, length: length) }.value
                let arg: [String: Any] = ["cursor": ["session_id": sessionID, "offset": offset], "close": false]
                _ = try await contentData("files/upload_session/append_v2", arg: arg, body: chunk, isUpload: true)
                offset += Int64(chunk.count)
                progress(offset)
                failures = 0
            } catch let error as HTTPError where error.dropboxCorrectOffset != nil {
                // The server already has more (or less) than we thought; continue from its offset.
                offset = error.dropboxCorrectOffset ?? offset
                progress(offset)
            } catch let error where !(error is CancellationError) && !(error is WiFiRequiredError)
                        && !((error as? HTTPError)?.isDropbox("insufficient_space") ?? false) && failures < 5 {
                failures += 1
                try await Task.sleep(for: .seconds(pow(2, Double(failures))))
            }
        }

        var commit: [String: Any] = ["path": Self.path(metadata.folderPath, metadata.filename), "mode": "add", "autorename": true, "mute": true]
        if let createdAt = metadata.createdAt {
            commit["client_modified"] = Self.dropboxDate(createdAt)
        }
        let finishArg: [String: Any] = ["cursor": ["session_id": sessionID, "offset": totalSize], "commit": commit]
        let file = try await withRetry {
            try await self.contentCall(FileMetadata.self, "files/upload_session/finish", arg: finishArg, body: Data())
        }
        progress(totalSize)
        return file.remoteFile
    }

    func fileInfo(for file: RemoteFile) async throws -> RemoteFile {
        try await rpc(FileMetadata.self, "files/get_metadata", ["path": file.id]).remoteFile
    }

    // MARK: Download, delete, play

    func download(_ file: RemoteFile, to destination: URL) async throws {
        try await http.download(contentRequest("files/download", arg: ["path": file.id], body: nil), to: destination)
    }

    func delete(_ file: RemoteFile) async throws {
        do {
            _ = try await rpcData("files/delete_v2", ["path": file.id])
        } catch let error as HTTPError where error.isDropbox("not_found") {
            // Already gone.
        }
    }

    func playableMedia(for file: RemoteFile, filename: String) async throws -> PlayableMedia {
        struct Link: Decodable { let link: String }
        let link = try await rpc(Link.self, "files/get_temporary_link", ["path": file.id])
        guard let url = URL(string: link.link) else { throw CloudProviderError.missingDownloadURL }
        return PlayableMedia(asset: AVURLAsset(url: url), retainedObjects: [])
    }

    // MARK: Sharing

    func createShareLink(for file: RemoteFile) async throws -> ShareLinkInfo {
        struct Link: Decodable { let url: String }
        let link: Link
        do {
            link = try await rpc(Link.self, "sharing/create_shared_link_with_settings", [
                "path": file.id,
                "settings": ["requested_visibility": "public", "audience": "public", "access": "viewer"],
            ])
        } catch let error as HTTPError where error.isDropbox("shared_link_already_exists") {
            struct Links: Decodable { let links: [Link] }
            guard let existing = try await rpc(Links.self, "sharing/list_shared_links", ["path": file.id, "direct_only": true]).links.first else {
                throw error
            }
            link = existing
        }
        guard let url = URL(string: link.url) else { throw CloudProviderError.missingDownloadURL }
        // Dropbox revokes links by URL, so the URL doubles as the permission ID.
        return ShareLinkInfo(url: url, permissionID: link.url)
    }

    func removeShareLink(permissionID: String, for file: RemoteFile) async throws {
        do {
            _ = try await rpcData("sharing/revoke_shared_link", ["url": permissionID])
        } catch let error as HTTPError where error.isDropbox("not_found") {
            // Already revoked.
        }
    }

    // MARK: Manifest

    func readManifest() async throws -> CatalogManifest? {
        do {
            let data = try await contentData("files/download", arg: ["path": "/\(AppConfig.manifestFilename)"], body: nil)
            return try CatalogManifest.decode(data)
        } catch let error as HTTPError where error.isDropbox("not_found") {
            return nil
        }
    }

    func writeManifest(_ manifest: CatalogManifest) async throws {
        let data = try manifest.encoded()
        let arg: [String: Any] = ["path": "/\(AppConfig.manifestFilename)", "mode": "overwrite", "mute": true]
        _ = try await withRetry { try await self.contentData("files/upload", arg: arg, body: data) }
    }

    // MARK: Requests

    /// RPC endpoint: JSON in, JSON out. Endpoints without arguments take the literal body `null`.
    private func rpcData(_ endpoint: String, _ argument: [String: Any]?) async throws -> Data {
        var request = URLRequest(url: Self.api.appending(path: endpoint))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try argument.map { try JSONSerialization.data(withJSONObject: $0) } ?? Data("null".utf8)
        return try await http.data(for: request).0
    }

    private func rpc<T: Decodable>(_ type: T.Type, _ endpoint: String, _ argument: [String: Any]?) async throws -> T {
        try JSONDecoder.api.decode(T.self, from: try await rpcData(endpoint, argument))
    }

    /// Content endpoint: arguments go in the `Dropbox-API-Arg` header, the file in the body.
    private func contentRequest(_ endpoint: String, arg: [String: Any], body: Data?) throws -> URLRequest {
        var request = URLRequest(url: Self.content.appending(path: endpoint))
        request.httpMethod = "POST"
        request.setValue(try Self.headerJSON(arg), forHTTPHeaderField: "Dropbox-API-Arg")
        if let body {
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    private func contentData(_ endpoint: String, arg: [String: Any], body: Data?, isUpload: Bool = false) async throws -> Data {
        try await http.data(for: contentRequest(endpoint, arg: arg, body: body), isUpload: isUpload).0
    }

    private func contentCall<T: Decodable>(_ type: T.Type, _ endpoint: String, arg: [String: Any], body: Data) async throws -> T {
        try JSONDecoder.api.decode(T.self, from: try await contentData(endpoint, arg: arg, body: body))
    }

    // MARK: Helpers

    private struct FileMetadata: Decodable {
        let id: String
        let path_display: String?
        let size: Int64?
        let content_hash: String?

        var remoteFile: RemoteFile {
            // Stored paths are relative to the app folder, without the leading slash, like the other providers.
            let path = (path_display ?? "").drop { $0 == "/" }
            return RemoteFile(id: id, path: String(path), sizeBytes: size ?? 0, checksum: content_hash ?? "")
        }
    }

    static func path(_ folder: String, _ filename: String) -> String {
        "/" + [folder, filename].filter { !$0.isEmpty }.joined(separator: "/")
    }

    /// Dropbox wants whole seconds in UTC: "2024-07-14T09:30:00Z".
    static func dropboxDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date)
    }

    /// HTTP headers must be ASCII, so Dropbox asks for non-ASCII characters as `\uXXXX` escapes.
    static func headerJSON(_ object: [String: Any]) throws -> String {
        let json = String(decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), as: UTF8.self)
        var escaped = ""
        for unit in json.utf16 {
            if unit < 0x80 {
                escaped.unicodeScalars.append(Unicode.Scalar(unit)!)
            } else {
                escaped += String(format: "\\u%04x", unit)
            }
        }
        return escaped
    }
}

private extension HTTPError {
    /// Dropbox reports API errors as HTTP 409 with an `error_summary` like "path/not_found/..".
    func isDropbox(_ tag: String) -> Bool {
        guard case .status(let code, let message) = self else { return false }
        return code == 409 && message.contains(tag)
    }

    /// For `incorrect_offset` upload errors, the offset the server expects next.
    var dropboxCorrectOffset: Int64? {
        guard case .status(409, let message) = self, message.contains("incorrect_offset"),
              let range = message.range(of: #""correct_offset":\s*(\d+)"#, options: .regularExpression) else { return nil }
        return Int64(message[range].split(separator: ":").last?.trimmingCharacters(in: .whitespaces) ?? "")
    }
}
