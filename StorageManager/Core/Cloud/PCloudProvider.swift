import Foundation
import AVFoundation
import os

/// pCloud via its HTTP JSON API (https://docs.pcloud.com).
///
/// The pCloud app is registered with **Private** folder access, so Offload only sees its own app folder and
/// every path here is relative to it (`/Videos/2024/2024-07/clip.mov`, `/index.json`), like Dropbox.
/// Accounts live in the US (`api.pcloud.com`) or the EU (`eapi.pcloud.com`); sign-in reports which, and the
/// host is stored with the token. pCloud has no PKCE, so sign-in uses the implicit grant (no client secret).
///
/// pCloud answers HTTP 200 for most failures, with a non-zero `result` and an `error` message in the body.
final class PCloudProvider: CloudProvider {
    let kind: ProviderKind = .pcloud
    let account: AccountKey
    let checksumKind: ChecksumKind = .sha1Hex

    private let http: AuthorizedHTTPClient
    private let base: URL
    private static let log = Logger(subsystem: "com.mujassir.offload", category: "pCloud")

    static let chunkSize = 8 * 1024 * 1024 // 8 MiB per `upload_write`
    static let defaultHost = "api.pcloud.com"
    static let redirectURI = "\(AppConfig.urlScheme)://pcloud-auth"

    static func oauthConfiguration() throws -> OAuthConfiguration {
        let clientID = AppConfig.pcloudClientID
        guard !clientID.isEmpty else { throw OAuthError.notConfigured("pCloud") }
        return OAuthConfiguration(
            authorizeURL: URL(string: "https://my.pcloud.com/oauth2/authorize")!,
            // Unused: the implicit grant has no code exchange and no refresh.
            tokenURL: URL(string: "https://\(defaultHost)/oauth2_token")!,
            clientID: clientID,
            redirectURI: redirectURI,
            scopes: [],
            usesImplicitGrant: true,
            // pCloud keeps a my.pcloud.com cookie; a private session lets "Add pCloud" sign in to another account.
            prefersEphemeralSession: true
        )
    }

    /// Only pCloud's own API hosts are accepted from the sign-in redirect.
    static func apiHost(from stored: String?) -> String {
        guard let stored = stored?.lowercased(), stored == "api.pcloud.com" || stored == "eapi.pcloud.com" else {
            return defaultHost
        }
        return stored
    }

    init(account: AccountKey, http: AuthorizedHTTPClient, host: String?) {
        self.account = account
        self.http = http
        self.base = URL(string: "https://\(Self.apiHost(from: host))")!
    }

    // MARK: Account

    func fetchIdentity() async throws -> AccountIdentity {
        let user = try await call(UserInfo.self, "userinfo")
        return AccountIdentity(providerUserID: String(user.userid), email: user.email ?? "", displayName: user.email ?? "pCloud")
    }

    func fetchQuota() async throws -> StorageQuota {
        let user = try await call(UserInfo.self, "userinfo")
        return StorageQuota(totalBytes: user.quota ?? 0, usedBytes: user.usedquota ?? 0)
    }

    // MARK: Upload (upload_create / upload_write / upload_save)

    func upload(fileURL: URL, metadata: UploadMetadata, progress: @escaping (Int64) -> Void) async throws -> RemoteFile {
        let totalSize = try FileHasher.fileSize(of: fileURL)
        let folderID = try await createFolders(metadata.folderPath)

        struct Created: Decodable { let uploadid: Int64 }
        let uploadID = try await withRetry { try await self.call(Created.self, "upload_create") }.uploadid

        var offset: Int64 = 0
        var failures = 0
        while offset < totalSize {
            try Task.checkCancellation()
            await TransferThrottle.waitWhilePaused()
            do {
                let length = Int(min(Int64(Self.chunkSize), totalSize - offset))
                let chunkStart = offset
                let chunk = try await Task.detached { try FileHasher.readChunk(of: fileURL, offset: chunkStart, length: length) }.value
                _ = try await call(Empty.self, "upload_write",
                                   ["uploadid": String(uploadID), "uploadoffset": String(offset)],
                                   method: "PUT", body: chunk, isUpload: true)
                offset += Int64(chunk.count)
                progress(offset)
                failures = 0
            } catch let error where !(error is CancellationError) && !(error is WiFiRequiredError)
                        && !(error is CloudProviderError) && !(error is OAuthError) && failures < 5 {
                failures += 1
                try await Task.sleep(for: .seconds(pow(2, Double(failures))))
                // Continue from what the server actually received.
                struct Info: Decodable { let size: Int64 }
                if let info = try? await call(Info.self, "upload_info", ["uploadid": String(uploadID)]) {
                    offset = info.size
                    progress(offset)
                }
            }
        }

        let parameters = Self.saveParameters(uploadID: uploadID, folderID: folderID, filename: metadata.filename, createdAt: metadata.createdAt)
        let saved = try await withRetry { try await self.call(MetadataResponse.self, "upload_save", parameters) }.metadata
        Self.log.info("Saved \(saved.name, privacy: .public) (\(saved.fileid ?? -1)) in folder \(folderID) (\(metadata.folderPath, privacy: .public))")
        progress(totalSize)
        return try await fileInfo(for: saved.remoteFile(folder: metadata.folderPath))
    }

    /// `upload_save` takes the folder by ID plus the file's name. Given `path`, pCloud treats it as the
    /// file's own full path and ignores `name`, which saved videos as "2026-12" with no extension.
    static func saveParameters(uploadID: Int64, folderID: Int64, filename: String, createdAt: Date?) -> [String: String] {
        var parameters = ["uploadid": String(uploadID), "folderid": String(folderID), "name": filename, "renameifexists": "1"]
        if let createdAt {
            parameters["mtime"] = String(Int64(createdAt.timeIntervalSince1970))
        }
        return parameters
    }

    /// pCloud has no recursive create, so each level of "Videos/2024/2024-07" is created in turn,
    /// by folder ID. Returns the last folder's ID (0, the root, for an empty path).
    private func createFolders(_ folderPath: String) async throws -> Int64 {
        struct Folder: Decodable { struct Metadata: Decodable { let folderid: Int64 }; let metadata: Metadata }
        var folderID: Int64 = 0
        for component in folderPath.split(separator: "/") where !component.isEmpty {
            let parent = folderID
            folderID = try await withRetry {
                try await self.call(Folder.self, "createfolderifnotexists", ["folderid": String(parent), "name": String(component)])
            }.metadata.folderid
        }
        return folderID
    }

    /// `checksumfile` returns the file's metadata and its SHA-1 in one call.
    func fileInfo(for file: RemoteFile) async throws -> RemoteFile {
        struct Checksum: Decodable { let sha1: String?; let metadata: Metadata }
        let result = try await call(Checksum.self, "checksumfile", ["fileid": file.id])
        var remote = result.metadata.remoteFile(folder: Self.folder(of: file.path))
        remote.checksum = result.sha1?.lowercased() ?? ""
        return remote
    }

    // MARK: Download, delete, play

    func download(_ file: RemoteFile, to destination: URL) async throws {
        // File links are pre-signed and time-limited, so the download itself needs no token.
        try await http.download(URLRequest(url: try await fileLink(["fileid": file.id, "forcedownload": "1"])),
                                to: destination, authorized: false)
    }

    func delete(_ file: RemoteFile) async throws {
        do {
            _ = try await call(Empty.self, "deletefile", ["fileid": file.id])
        } catch PCloudError.notFound {
            // Already gone.
        }
    }

    func playableMedia(for file: RemoteFile, filename: String) async throws -> PlayableMedia {
        let url = try await fileLink(["fileid": file.id])
        #if DEBUG
        // Check what the content server answers for the first bytes, the way AVPlayer starts.
        var probe = URLRequest(url: url)
        probe.setValue("bytes=0-1", forHTTPHeaderField: "Range")
        if let (_, response) = try? await URLSession.shared.data(for: probe), let http = response as? HTTPURLResponse {
            Self.log.info("Stream \(file.id, privacy: .public) from \(url.host() ?? "?", privacy: .public): HTTP \(http.statusCode), \(http.value(forHTTPHeaderField: "Content-Type") ?? "no type", privacy: .public), range \(http.value(forHTTPHeaderField: "Content-Range") ?? "none", privacy: .public)")
        }
        #endif
        // AVPlayer picks the format from the link's extension or Content-Type. Videos saved without an
        // extension (the upload_save bug above) come back as application/octet-stream and never load.
        let options: [String: Any] = url.pathExtension.isEmpty ? [AVURLAssetOverrideMIMETypeKey: "video/mp4"] : [:]
        return PlayableMedia(asset: AVURLAsset(url: url, options: options), retainedObjects: [])
    }

    // MARK: Sharing

    func createShareLink(for file: RemoteFile) async throws -> ShareLinkInfo {
        struct PubLink: Decodable { let link: String; let linkid: Int64 }
        let link = try await call(PubLink.self, "getfilepublink", ["fileid": file.id])
        guard let url = URL(string: link.link) else { throw CloudProviderError.missingDownloadURL }
        return ShareLinkInfo(url: url, permissionID: String(link.linkid))
    }

    func removeShareLink(permissionID: String, for file: RemoteFile) async throws {
        do {
            _ = try await call(Empty.self, "deletepublink", ["linkid": permissionID])
        } catch PCloudError.notFound {
            // Already removed.
        }
    }

    // MARK: Manifest

    func readManifest() async throws -> CatalogManifest? {
        let link: URL
        do {
            link = try await fileLink(["path": "/\(AppConfig.manifestFilename)"])
        } catch PCloudError.notFound {
            return nil
        }
        let (data, _) = try await http.data(for: URLRequest(url: link), authorized: false)
        return try CatalogManifest.decode(data)
    }

    func writeManifest(_ manifest: CatalogManifest) async throws {
        let data = try manifest.encoded()
        // `uploadfile` with PUT takes the raw body; without `renameifexists` it replaces the existing file.
        _ = try await withRetry {
            try await self.call(Empty.self, "uploadfile", ["path": "/", "filename": AppConfig.manifestFilename, "nopartial": "1"],
                                method: "PUT", body: data)
        }
    }

    // MARK: Requests

    private func fileLink(_ parameters: [String: String]) async throws -> URL {
        struct Link: Decodable { let hosts: [String]; let path: String }
        let link = try await call(Link.self, "getfilelink", parameters)
        guard let host = link.hosts.first, let url = URL(string: "https://\(host)\(link.path)") else {
            Self.log.error("getfilelink gave no usable link (\(link.hosts.count) hosts)")
            throw CloudProviderError.missingDownloadURL
        }
        return url
    }

    func request(_ method: String, _ parameters: [String: String] = [:], httpMethod: String = "GET", body: Data? = nil) -> URLRequest {
        var components = URLComponents(url: base.appending(path: method), resolvingAgainstBaseURL: false)!
        if !parameters.isEmpty {
            components.queryItems = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var request = URLRequest(url: components.url!)
        request.httpMethod = httpMethod
        if let body {
            request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    private func call<T: Decodable>(_ type: T.Type, _ method: String, _ parameters: [String: String] = [:],
                                    method httpMethod: String = "GET", body: Data? = nil, isUpload: Bool = false) async throws -> T {
        let (data, _) = try await http.data(for: request(method, parameters, httpMethod: httpMethod, body: body), isUpload: isUpload)
        try Self.checkResult(data)
        return try JSONDecoder.api.decode(T.self, from: data)
    }

    /// Turns a non-zero `result` into an error the rest of the app understands.
    static func checkResult(_ data: Data) throws {
        struct Status: Decodable { let result: Int; let error: String? }
        let status = try JSONDecoder.api.decode(Status.self, from: data)
        guard status.result != 0 else { return }
        let message = status.error ?? String(localized: "pCloud error \(status.result)")
        switch status.result {
        // Log in required / failed, invalid or expired access token.
        case 1000, 2000, 2094, 2095: throw OAuthError.noRefreshToken
        // Over quota.
        case 2008: throw CloudProviderError.notEnoughSpace
        // Directory or file does not exist.
        case 2005, 2009: throw PCloudError.notFound
        // Too many login tries, internal errors, "please try again": worth a retry.
        case 4000, 5000...5999: throw HTTPError.status(503, message)
        default: throw HTTPError.status(400, message)
        }
    }

    // MARK: Helpers

    private struct Empty: Decodable {}

    private struct UserInfo: Decodable {
        let userid: Int64
        let email: String?
        let quota: Int64?
        let usedquota: Int64?
    }

    private struct MetadataResponse: Decodable { let metadata: Metadata }

    struct Metadata: Decodable {
        let fileid: Int64?
        let name: String
        let size: Int64?

        /// Stored paths are relative to the app folder, without the leading slash, like the other providers.
        func remoteFile(folder: String) -> RemoteFile {
            let path = [folder, name].filter { !$0.isEmpty }.joined(separator: "/")
            return RemoteFile(id: fileid.map(String.init) ?? "", path: path, sizeBytes: size ?? 0, checksum: "")
        }
    }

    static func path(_ folder: String, _ filename: String) -> String {
        "/" + [folder, filename].filter { !$0.isEmpty }.joined(separator: "/")
    }

    static func folder(of path: String) -> String {
        path.split(separator: "/").dropLast().joined(separator: "/")
    }
}

nonisolated enum PCloudError: Error {
    case notFound
}
