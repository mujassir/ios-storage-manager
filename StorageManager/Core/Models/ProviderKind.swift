import Foundation

/// Cloud services the app can move videos to. Raw values are persisted (CloudKit, manifest), never rename them.
nonisolated enum ProviderKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case googleDrive
    case oneDrive
    case dropbox
    case pcloud

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .googleDrive: "Google Drive"
        case .oneDrive: "OneDrive"
        case .dropbox: "Dropbox"
        case .pcloud: "pCloud"
        }
    }

    /// SF Symbol used as a badge in lists and the gallery.
    var symbolName: String {
        switch self {
        case .googleDrive: "externaldrive.fill.badge.icloud"
        case .oneDrive: "cloud.fill"
        case .dropbox: "shippingbox.fill"
        case .pcloud: "p.circle.fill"
        }
    }

    var freeTierDescription: String {
        switch self {
        case .googleDrive: String(localized: "15 GB free (shared with Gmail and Google Photos)")
        case .oneDrive: String(localized: "5 GB free with a Microsoft account")
        case .dropbox: String(localized: "2 GB free with Dropbox Basic")
        case .pcloud: String(localized: "Up to 10 GB free with pCloud")
        }
    }
}

/// Which checksum a provider reports for uploaded files. Used to verify an upload before deleting the original.
nonisolated enum ChecksumKind: Sendable {
    /// Google Drive `md5Checksum`, lowercase hex.
    case md5Hex
    /// OneDrive `quickXorHash`, base64.
    case quickXorBase64
    /// Dropbox `content_hash`: SHA-256 of the SHA-256s of each 4 MiB block, lowercase hex.
    case dropboxContentHash
    /// pCloud `checksumfile` `sha1`, lowercase hex (the only checksum reported in both US and EU regions).
    case sha1Hex
}
