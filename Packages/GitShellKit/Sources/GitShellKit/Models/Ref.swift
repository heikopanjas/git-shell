import Foundation

/// One Ref record from the `refs` command.
public struct Ref: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case branch
        case tag
    }

    public var id: String {
        return self.fullName
    }

    public let kind: Kind
    /// The full ref, for example `refs/heads/main`.
    public let fullName: String
    /// The ref without its `refs/heads/` or `refs/tags/` prefix.
    public let name: String
    /// The commit hash; for an annotated tag, the tagged commit.
    public let commit: String
    public let date: Date?
    public let subject: String

    public init(kind: Kind, fullName: String, name: String, commit: String, date: Date?, subject: String) {
        self.kind = kind
        self.fullName = fullName
        self.name = name
        self.commit = commit
        self.date = date
        self.subject = subject
    }
}
