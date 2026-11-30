import Foundation

/// Picks which connected account each video goes to. Prefers the account with the most free space,
/// keeps a safety margin, and remembers space already reserved by earlier files in the same batch.
nonisolated struct StorageAllocator: Sendable {
    /// Space left free in every account so a provider never hits 100% full.
    static let defaultHeadroom: Int64 = 100 * 1024 * 1024

    private(set) var freeBytes: [AccountKey: Int64]
    /// Accounts whose free space the provider doesn't report. They're used when picked explicitly, and
    /// in automatic mode only once no account with known space fits; the upload itself fails if full.
    let unknownSpace: Set<AccountKey>
    let headroom: Int64

    init(freeBytes: [AccountKey: Int64], unknownSpace: Set<AccountKey> = [], headroom: Int64 = StorageAllocator.defaultHeadroom) {
        self.freeBytes = freeBytes
        self.unknownSpace = unknownSpace
        self.headroom = headroom
    }

    /// Returns the account to use, or nil if none fits. Reserves the space when successful.
    /// - Parameter preferred: a specific account the user chose; nil means automatic.
    mutating func allocate(sizeBytes: Int64, preferred: AccountKey? = nil) -> AccountKey? {
        let candidate: AccountKey?
        if let preferred {
            candidate = fits(sizeBytes, in: preferred) ? preferred : nil
        } else {
            candidate = freeBytes
                .filter { !unknownSpace.contains($0.key) && fits(sizeBytes, in: $0.key) }
                .max { lhs, rhs in
                    lhs.value == rhs.value ? lhs.key.description > rhs.key.description : lhs.value < rhs.value
                }?
                .key
                ?? unknownSpace.min { $0.description < $1.description }
        }
        if let candidate, !unknownSpace.contains(candidate) { freeBytes[candidate, default: 0] -= sizeBytes }
        return candidate
    }

    /// Gives space back, e.g. when an upload failed.
    mutating func release(sizeBytes: Int64, from account: AccountKey) {
        guard !unknownSpace.contains(account) else { return }
        freeBytes[account, default: 0] += sizeBytes
    }

    func fits(_ sizeBytes: Int64, in account: AccountKey) -> Bool {
        unknownSpace.contains(account) || (freeBytes[account] ?? 0) - headroom >= sizeBytes
    }

    var totalFreeBytes: Int64 {
        freeBytes.filter { !unknownSpace.contains($0.key) }.values.reduce(0) { $0 + max(0, $1 - headroom) }
    }
}
