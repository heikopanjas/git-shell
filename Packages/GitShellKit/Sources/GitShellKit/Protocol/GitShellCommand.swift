import Foundation

/// One protocol-version-1 command with its typed arguments (spec section 2).
public enum GitShellCommand: Sendable, Hashable {
    case protocolVersion
    case list
    case create(name: String)
    case delete(name: String)
    case rename(from: String, to: String)
    case describe(name: String, description: String)
    case setHead(name: String, branch: String)
    case refs(name: String)
    case log(name: String, revision: String?, count: Int?)
    case mirror(name: String, url: String)
    case sync(name: String)
    case mirrorStatus(name: String)
    case detach(name: String)

    public static let defaultTimeout: TimeInterval = 30
    /// The server may wait up to 10 minutes for a running cron sync.
    public static let syncTimeout: TimeInterval = 11 * 60
    public static let maximumLogCount = 1_000

    /// The command word sent to the server.
    public var name: String {
        switch self {
            case .protocolVersion:
                return "protocol"
            case .list:
                return "list"
            case .create:
                return "create"
            case .delete:
                return "delete"
            case .rename:
                return "rename"
            case .describe:
                return "describe"
            case .setHead:
                return "set-head"
            case .refs:
                return "refs"
            case .log:
                return "log"
            case .mirror:
                return "mirror"
            case .sync:
                return "sync"
            case .mirrorStatus:
                return "mirror-status"
            case .detach:
                return "detach"
        }
    }

    /// The UTF-8 description plus a newline for `describe`; `nil` for every other command.
    public var standardInput: Data? {
        if case .describe(_, let description) = self {
            return Data((description + "\n").utf8)
        }
        return nil
    }

    /// `nil` means no timeout: only `mirror`, which the user cancels.
    public var timeout: TimeInterval? {
        switch self {
            case .mirror:
                return nil
            case .sync:
                return Self.syncTimeout
            default:
                return Self.defaultTimeout
        }
    }

    /// Validates the arguments and returns the remote argument list, command word first.
    /// Throws `GitShellError.invalidArgument` before anything is sent.
    public func remoteArguments() throws -> [String] {
        switch self {
            case .protocolVersion:
                return [self.name]
            case .list:
                return [self.name]
            case .create(let name):
                return [self.name, try Self.checkedName(name)]
            case .delete(let name):
                return [self.name, try Self.checkedName(name)]
            case .rename(let from, let to):
                return [self.name, try Self.checkedName(from), try Self.checkedName(to)]
            case .describe(let name, _):
                return [self.name, try Self.checkedName(name)]
            case .setHead(let name, let branch):
                return [self.name, try Self.checkedName(name), try Self.checkedRevision(branch)]
            case .refs(let name):
                return [self.name, try Self.checkedName(name)]
            case .log(let name, let revision, let count):
                return try self.logArguments(name: name, revision: revision, count: count)
            case .mirror(let name, let url):
                return [self.name, try Self.checkedName(name), try Self.checkedURL(url)]
            case .sync(let name):
                return [self.name, try Self.checkedName(name)]
            case .mirrorStatus(let name):
                return [self.name, try Self.checkedName(name)]
            case .detach(let name):
                return [self.name, try Self.checkedName(name)]
        }
    }

    // MARK: - Argument checks

    private func logArguments(name: String, revision: String?, count: Int?) throws -> [String] {
        var arguments = [self.name, try Self.checkedName(name)]
        if let revision {
            arguments.append(try Self.checkedRevision(revision))
        }
        else if count != nil {
            // `count` is positional, so a count without a revision needs the default revision in front of it.
            arguments.append("HEAD")
        }
        if let count {
            guard (1 ... Self.maximumLogCount).contains(count) == true else {
                throw GitShellError.invalidArgument("The commit count must be between 1 and \(Self.maximumLogCount).")
            }
            arguments.append(String(count))
        }
        return arguments
    }

    private static func checkedName(_ name: String) throws -> String {
        if let problem = Validation.repositoryNameProblem(name) {
            throw GitShellError.invalidArgument("“\(name)” isn't a valid repository name. \(problem.message).")
        }
        return name
    }

    private static func checkedRevision(_ revision: String) throws -> String {
        guard Validation.isSafeRevision(revision) == true else {
            throw GitShellError.invalidArgument("“\(revision)” isn't a valid branch or revision.")
        }
        return revision
    }

    private static func checkedURL(_ url: String) throws -> String {
        guard let normalized = Validation.normalizedGitHubURL(url) else {
            throw GitShellError.invalidArgument("“\(url)” isn't a public GitHub repository URL.")
        }
        return normalized
    }
}
