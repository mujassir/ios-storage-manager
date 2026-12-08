import Foundation
import CryptoKit
import Testing
@testable import StorageManager

struct PCloudTests {
    // MARK: Sign-in redirect

    @Test func implicitRedirectReadsTokenAndHostFromFragment() throws {
        let url = URL(string: "offload://pcloud-auth#access_token=abc123&token_type=bearer&uid=42&state=xyz&locationid=2&hostname=eapi.pcloud.com")!
        let tokens = try OAuthClient.implicitTokens(from: url, expectedState: "xyz")
        #expect(tokens.accessToken == "abc123")
        #expect(tokens.refreshToken == nil)
        #expect(tokens.apiHost == "eapi.pcloud.com")
        #expect(!tokens.isExpired)
    }

    @Test func implicitRedirectRejectsWrongState() {
        let url = URL(string: "offload://pcloud-auth#access_token=abc&state=other")!
        #expect(throws: OAuthError.self) { try OAuthClient.implicitTokens(from: url, expectedState: "xyz") }
    }

    @Test func implicitRedirectReportsProviderError() {
        let url = URL(string: "offload://pcloud-auth?error=access_denied&state=xyz")!
        #expect {
            try OAuthClient.implicitTokens(from: url, expectedState: "xyz")
        } throws: { error in
            if case OAuthError.providerError(let message) = error { return message == "access_denied" }
            return false
        }
    }

    @Test func implicitRedirectWithoutTokenFails() {
        let url = URL(string: "offload://pcloud-auth#state=xyz")!
        #expect(throws: OAuthError.self) { try OAuthClient.implicitTokens(from: url, expectedState: "xyz") }
    }

    @Test func tokensWithoutHostStillDecode() throws {
        // Tokens saved before `apiHost` existed must keep loading from the Keychain.
        let json = #"{"accessToken":"a","refreshToken":"r","expiresAt":0}"#
        let tokens = try JSONDecoder().decode(TokenSet.self, from: Data(json.utf8))
        #expect(tokens.apiHost == nil)
    }

    // MARK: Hosts and paths

    @Test func onlyPCloudHostsAreAccepted() {
        #expect(PCloudProvider.apiHost(from: "eapi.pcloud.com") == "eapi.pcloud.com")
        #expect(PCloudProvider.apiHost(from: "API.PCLOUD.COM") == "api.pcloud.com")
        #expect(PCloudProvider.apiHost(from: "evil.example.com") == "api.pcloud.com")
        #expect(PCloudProvider.apiHost(from: nil) == "api.pcloud.com")
    }

    @Test func pathsAreRelativeToTheAppFolder() {
        #expect(PCloudProvider.path("Videos/2024/2024-07", "") == "/Videos/2024/2024-07")
        #expect(PCloudProvider.path("", "index.json") == "/index.json")
        #expect(PCloudProvider.folder(of: "Videos/2024/2024-07/clip.mov") == "Videos/2024/2024-07")
        let file = PCloudProvider.Metadata(fileid: 7, name: "clip.mov", size: 10).remoteFile(folder: "Videos/2024")
        #expect(file == RemoteFile(id: "7", path: "Videos/2024/clip.mov", sizeBytes: 10, checksum: ""))
    }

    @Test func uploadSaveUsesFolderIDAndName() {
        // With `path`, pCloud ignores `name` and names the file after the folder ("2026-12", no extension).
        let parameters = PCloudProvider.saveParameters(uploadID: 9, folderID: 123, filename: "IMG_0001.MOV",
                                                       createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        #expect(parameters["folderid"] == "123")
        #expect(parameters["name"] == "IMG_0001.MOV")
        #expect(parameters["path"] == nil)
        #expect(parameters["uploadid"] == "9")
        #expect(parameters["mtime"] == "1700000000")
    }

    // MARK: Errors

    @Test func zeroResultIsSuccess() throws {
        try PCloudProvider.checkResult(Data(#"{"result":0}"#.utf8))
    }

    @Test func resultCodesMapToAppErrors() {
        func error(_ code: Int) -> Error? {
            do { try PCloudProvider.checkResult(Data(#"{"result":\#(code),"error":"x"}"#.utf8)); return nil } catch { return error }
        }
        #expect(error(2094) is OAuthError)
        #expect(error(2008) as? CloudProviderError == .notEnoughSpace)
        #expect(error(2009) as? PCloudError == .notFound)
        #expect((error(5000) as? HTTPError)?.isTransient == true)
        #expect((error(2003) as? HTTPError)?.isTransient == false)
    }

    // MARK: Checksum

    @Test func sha1MatchesCryptoKitAcrossChunks() throws {
        let data = Data((0..<(FileHasher.chunkSize + 123)).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        let url = FileManager.default.temporaryDirectory.appending(path: "pcloud-\(UUID().uuidString).bin")
        try data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let expected = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #expect(try FileHasher.checksum(of: url, kind: .sha1Hex) == expected)
    }

    @Test func pCloudIsOfferedAsAProvider() {
        #expect(ProviderKind.allCases.contains(.pcloud))
        #expect(ProviderKind.pcloud.displayName == "pCloud")
    }
}
