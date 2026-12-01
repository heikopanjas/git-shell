import Foundation

/// Where the server is and how clone URLs look (spec section 9).
public struct ServerSettings: Sendable, Hashable {
    public static let standard = ServerSettings(host: "git.example.com", user: "git", port: 22, repositoryPath: "repos")

    public let host: String
    public let user: String
    public let port: Int
    /// Used only for clone URLs; the server's own directory is fixed in `gsc-lib.sh`.
    public let repositoryPath: String

    /// `<user>@<host>`, the ssh destination.
    public var destination: String {
        return "\(self.user)@\(self.host)"
    }

    public var isValid: Bool {
        if Self.hostProblem(self.host) != nil {
            return false
        }
        if Self.userProblem(self.user) != nil {
            return false
        }
        if Self.portProblem(self.port) != nil {
            return false
        }
        return Self.repositoryPathProblem(self.repositoryPath) == nil
    }

    public init(host: String, user: String, port: Int, repositoryPath: String) {
        self.host = host
        self.user = user
        self.port = port
        self.repositoryPath = repositoryPath
    }

    /// `<user>@<host>:<repository path>/<name>.git` (FR-16).
    public func cloneURL(for name: String) -> String {
        return "\(self.user)@\(self.host):\(self.repositoryPath)/\(name).git"
    }

    // MARK: - Field rules

    /// Host and user end up as one ssh argument, so a leading hyphen is refused too: ssh would read it as an option.
    public static func hostProblem(_ host: String) -> String? {
        return Self.wordProblem(host, field: "host")
    }

    public static func userProblem(_ user: String) -> String? {
        return Self.wordProblem(user, field: "user")
    }

    public static func portProblem(_ port: Int) -> String? {
        if (1 ... 65_535).contains(port) == false {
            return "The port must be between 1 and 65535."
        }
        return nil
    }

    public static func repositoryPathProblem(_ path: String) -> String? {
        if let problem = Self.wordProblem(path, field: "repository path") {
            return problem
        }
        if path.hasPrefix("/") == true {
            return "The repository path can't start or end with “/”."
        }
        if path.hasSuffix("/") == true {
            return "The repository path can't start or end with “/”."
        }
        return nil
    }

    private static func wordProblem(_ value: String, field: String) -> String? {
        if value.isEmpty == true {
            return "Enter a \(field)."
        }
        if value.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) }) == true {
            return "The \(field) can't contain spaces."
        }
        if value.hasPrefix("-") == true {
            return "The \(field) can't start with “-”."
        }
        return nil
    }
}
