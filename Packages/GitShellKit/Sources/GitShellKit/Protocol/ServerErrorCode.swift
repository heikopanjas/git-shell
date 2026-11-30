/// The `<code>` field of a server error line (`error<TAB><code><TAB><message>`).
public enum ServerErrorCode: String, Sendable {
    case usage
    case invalidName = "invalid-name"
    case invalidRef = "invalid-ref"
    case invalidRev = "invalid-rev"
    case invalidCount = "invalid-count"
    case invalidURL = "invalid-url"
    case notFound = "not-found"
    case exists
    case notMirror = "not-mirror"
    case isMirror = "is-mirror"
    case syncFailed = "sync-failed"
    case unknown
}
