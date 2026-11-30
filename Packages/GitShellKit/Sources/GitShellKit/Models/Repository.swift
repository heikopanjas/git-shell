import Foundation

/// One Repository record from the `list` command.
public struct Repository: Sendable, Hashable, Identifiable {
    public var id: String {
        return self.name
    }

    public let name: String
    /// The default branch (`head`); `nil` for an empty repository.
    public let defaultBranch: String?
    /// The newest branch or tag date; `nil` for an empty repository.
    public let lastChange: Date?
    public let sizeKiB: Int
    /// `nil` for a normal repository.
    public let mirror: MirrorInfo?
    /// May be empty.
    public let description: String

    public var isMirror: Bool {
        return self.mirror != nil
    }

    public init(name: String, defaultBranch: String?, lastChange: Date?, sizeKiB: Int, mirror: MirrorInfo?, description: String) {
        self.name = name
        self.defaultBranch = defaultBranch
        self.lastChange = lastChange
        self.sizeKiB = sizeKiB
        self.mirror = mirror
        self.description = description
    }
}
