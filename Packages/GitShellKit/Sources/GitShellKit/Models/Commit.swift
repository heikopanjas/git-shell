import Foundation

/// One Commit record from the `log` command.
public struct Commit: Sendable, Hashable, Identifiable {
    public var id: String {
        return self.hash
    }

    public let hash: String
    /// Empty for a root commit.
    public let parents: [String]
    public let date: Date
    public let author: String
    public let subject: String

    public var isMerge: Bool {
        return self.parents.count > 1
    }

    public init(hash: String, parents: [String], date: Date, author: String, subject: String) {
        self.hash = hash
        self.parents = parents
        self.date = date
        self.author = author
        self.subject = subject
    }
}
