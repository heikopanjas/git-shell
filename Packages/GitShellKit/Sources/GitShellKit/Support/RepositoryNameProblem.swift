/// Why a repository name is rejected, with the text the sheets show under the field.
public enum RepositoryNameProblem: Sendable, Hashable {
    case empty
    case invalidCharacters
    case leadingDotOrHyphen
    case gitSuffix

    public var message: String {
        switch self {
            case .empty:
                return "Enter a name"
            case .invalidCharacters:
                return "Use letters, digits, dot, underscore and hyphen only"
            case .leadingDotOrHyphen:
                return "Can't start with a dot or hyphen"
            case .gitSuffix:
                return "Leave out .git; it is added on the server"
        }
    }
}
