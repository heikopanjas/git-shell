import Foundation

/// The mirror fields of a Repository record.
public struct MirrorInfo: Sendable, Hashable {
    /// `https://github.com/<owner>/<repo>.git`
    public let upstream: URL
    /// The time of the last successful sync.
    public let lastSuccessfulSync: Date?
    /// `true` when the last sync attempt ended with `error`.
    public let lastAttemptFailed: Bool

    /// The upstream URL without `.git`, for opening in a browser.
    public var webURL: URL {
        return MirrorInfo.webURL(for: self.upstream)
    }

    public init(upstream: URL, lastSuccessfulSync: Date?, lastAttemptFailed: Bool) {
        self.upstream = upstream
        self.lastSuccessfulSync = lastSuccessfulSync
        self.lastAttemptFailed = lastAttemptFailed
    }

    /// Strips one trailing `.git` from an upstream URL.
    public static func webURL(for upstream: URL) -> URL {
        let text = upstream.absoluteString
        guard text.hasSuffix(".git") == true else {
            return upstream
        }
        return URL(string: String(text.dropLast(4))) ?? upstream
    }
}
