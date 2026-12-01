import Foundation

/// Client-side copies of the server's input rules (spec sections 2 and 7).
public enum Validation {
    private static let githubPrefix = "https://github.com/"

    // MARK: - Repository names

    /// `nil` when `name` is a valid repository name.
    public static func repositoryNameProblem(_ name: String) -> RepositoryNameProblem? {
        guard let first = name.unicodeScalars.first else {
            return .empty
        }
        if Self.isNameCharacter(first) == false {
            return .invalidCharacters
        }
        if first == "." {
            return .leadingDotOrHyphen
        }
        if first == "-" {
            return .leadingDotOrHyphen
        }
        if name.unicodeScalars.allSatisfy(Self.isNameCharacter) == false {
            return .invalidCharacters
        }
        if name.hasSuffix(".git") == true {
            return .gitSuffix
        }
        return nil
    }

    public static func isValidRepositoryName(_ name: String) -> Bool {
        return Self.repositoryNameProblem(name) == nil
    }

    // MARK: - GitHub URLs

    /// Trims whitespace, adds `https://` to a leading `github.com/` and drops one trailing `/`.
    /// Returns the result when it is a valid GitHub repository URL, otherwise `nil`.
    public static func normalizedGitHubURL(_ input: String) -> String? {
        guard let parts = Self.gitHubParts(input) else {
            return nil
        }
        return parts.url
    }

    /// The repo segment of a valid GitHub URL, without `.git`.
    public static func suggestedName(forGitHubURL input: String) -> String? {
        guard let parts = Self.gitHubParts(input) else {
            return nil
        }
        return parts.repository
    }

    /// `<owner>/<repo>` of a valid GitHub URL, without `.git`: the path GitHub's REST API uses (FR-18).
    public static func gitHubRepositoryPath(_ input: String) -> String? {
        guard let parts = Self.gitHubParts(input) else {
            return nil
        }
        return parts.owner + "/" + parts.repository
    }

    // MARK: - Revisions and branches

    /// Whether `value` can be passed to the server as a revision or branch argument.
    /// Remote arguments are re-split by `git-shell`, so whitespace and quotes are refused.
    public static func isSafeRevision(_ value: String) -> Bool {
        guard value.isEmpty == false else {
            return false
        }
        if value.hasPrefix("-") == true {
            return false
        }
        let forbidden = CharacterSet.whitespacesAndNewlines.union(.controlCharacters).union(CharacterSet(charactersIn: "'\"\\"))
        return value.unicodeScalars.contains { forbidden.contains($0) } == false
    }

    // MARK: - Helpers

    private static func gitHubParts(_ input: String) -> (url: String, owner: String, repository: String)? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("github.com/") == true {
            text = "https://" + text
        }
        if text.hasSuffix("/") == true {
            text.removeLast()
        }
        guard text.hasPrefix(Self.githubPrefix) == true else {
            return nil
        }
        let path = text.dropFirst(Self.githubPrefix.count)
        let segments = path.split(separator: "/", omittingEmptySubsequences: false)
        guard segments.count == 2 else {
            return nil
        }
        var repository = String(segments[1])
        if repository.hasSuffix(".git") == true {
            repository.removeLast(4)
        }
        let owner = String(segments[0])
        guard Self.isValidSegment(owner) == true else {
            return nil
        }
        guard Self.isValidSegment(repository) == true else {
            return nil
        }
        return (text, owner, repository)
    }

    /// `[A-Za-z0-9_][A-Za-z0-9._-]*`
    private static func isValidSegment(_ segment: String) -> Bool {
        guard let first = segment.unicodeScalars.first else {
            return false
        }
        if Self.isNameCharacter(first) == false {
            return false
        }
        if first == "." {
            return false
        }
        if first == "-" {
            return false
        }
        return segment.unicodeScalars.allSatisfy(Self.isNameCharacter)
    }

    private static func isNameCharacter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar {
            case "A" ... "Z":
                return true
            case "a" ... "z":
                return true
            case "0" ... "9":
                return true
            case ".":
                return true
            case "_":
                return true
            case "-":
                return true
            default:
                return false
        }
    }
}
