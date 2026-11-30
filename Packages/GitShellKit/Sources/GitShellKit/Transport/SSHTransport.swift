/// Runs one remote command. Tests swap in a fake.
public protocol SSHTransport: Sendable {
    /// Returns the finished command's output and exit status.
    /// Throws `GitShellError.timeout` on timeout and `CancellationError` when the task is cancelled.
    func run(_ invocation: SSHInvocation) async throws -> CommandResult
}
