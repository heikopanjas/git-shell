import Foundation

/// Every way a GitShell command can fail.
public enum GitShellError: Error, Sendable, Equatable {
    /// The server rejected the command with an `error` line on stderr.
    case server(code: ServerErrorCode, message: String)
    /// ssh exited with status 255: connection or authentication failed.
    case connection(message: String)
    /// A non-zero exit without an `error` line, usually raw git or git-shell output.
    case unexpected(exitStatus: Int32, stderr: String)
    case protocolMismatch(serverVersion: String)
    case malformedOutput(command: String, line: String)
    case timeout(command: String)
    /// Client-side validation failed; nothing was sent.
    case invalidArgument(String)
}

extension GitShellError: LocalizedError {
    public var errorDescription: String? {
        switch self {
            case .server(_, let message):
                return message
            case .connection(let message):
                if message.isEmpty == true {
                    return "ssh couldn't connect and gave no reason."
                }
                return message
            case .unexpected(let exitStatus, let stderr):
                if stderr.isEmpty == true {
                    return "The command failed with exit status \(exitStatus)."
                }
                return stderr
            case .protocolMismatch(let serverVersion):
                return "The server scripts speak protocol \(serverVersion); this GitShell needs \(GitShellClient.supportedProtocolVersion)."
            case .malformedOutput(let command, _):
                return "The server sent output for “\(command)” that GitShell can't read."
            case .timeout(let command):
                return "The server didn't finish “\(command)” in time."
            case .invalidArgument(let message):
                return message
        }
    }
}
