import Foundation

/// The MirrorStatus record from the `mirror-status` command.
public struct MirrorStatus: Sendable, Hashable {
    public let upstream: URL
    public let lastSuccessfulSync: Date?
    public let lastAttemptFailed: Bool
    /// The git error of the last failed attempt; empty after a successful attempt.
    public let message: String

    public var webURL: URL {
        return MirrorInfo.webURL(for: self.upstream)
    }

    public init(upstream: URL, lastSuccessfulSync: Date?, lastAttemptFailed: Bool, message: String) {
        self.upstream = upstream
        self.lastSuccessfulSync = lastSuccessfulSync
        self.lastAttemptFailed = lastAttemptFailed
        self.message = message
    }
}
