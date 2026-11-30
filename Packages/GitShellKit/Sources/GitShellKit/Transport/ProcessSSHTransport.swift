import Foundation

/// Runs `/usr/bin/ssh` once per command and shares one connection between commands (spec section 6).
public struct ProcessSSHTransport: SSHTransport {
    public static let defaultExecutableURL = URL(fileURLWithPath: "/usr/bin/ssh")
    public static let defaultMaximumProcesses = 4
    /// macOS limits socket paths to 104 bytes including the NUL. While it sets up the master,
    /// ssh binds to `<ControlPath>.<16 random characters>` first, so the expanded path may use 104 - 1 - 17 = 86 bytes.
    static let maximumControlPathLength = 86
    /// `%C` expands to a 40-character hash.
    private static let expandedControlHashLength = 40

    /// The program to run; tests point it at a fake-ssh script.
    public let executableURL: URL
    /// Where ssh keeps its control sockets; `nil` turns connection sharing off.
    public let controlDirectory: URL?
    private let semaphore: AsyncSemaphore

    public init(
        executableURL: URL = Self.defaultExecutableURL, controlDirectory: URL? = Self.defaultControlDirectory(),
        maximumProcesses: Int = Self.defaultMaximumProcesses
    ) {
        // Writing stdin to an ssh that already exited must fail with EPIPE, not kill the app.
        signal(SIGPIPE, SIG_IGN)
        self.executableURL = executableURL
        self.semaphore = AsyncSemaphore(value: maximumProcesses)
        if let controlDirectory {
            self.controlDirectory = Self.preparedControlDirectory(controlDirectory)
        }
        else {
            self.controlDirectory = nil
        }
    }

    /// `/tmp/gitshell-<uid>/`. A path under the home directory leaves too little of the 86 bytes for `cm-%C`.
    public static func defaultControlDirectory() -> URL? {
        return URL(fileURLWithPath: "/tmp/gitshell-\(getuid())", isDirectory: true)
    }

    /// Creates the directory with mode 0700 if needed and returns it only if it is safe to use:
    /// a real directory (not a symlink), owned by this user, accessible by nobody else.
    /// `/tmp` is shared by all users, so another user could have created the path first.
    static func preparedControlDirectory(_ directory: URL) -> URL? {
        let path = directory.path
        if mkdir(path, 0o700) != 0 {
            guard errno == EEXIST else {
                return nil
            }
        }
        var info = stat()
        guard lstat(path, &info) == 0 else {
            return nil
        }
        guard (info.st_mode & S_IFMT) == S_IFDIR else {
            return nil
        }
        guard info.st_uid == getuid() else {
            return nil
        }
        guard (info.st_mode & 0o777) == 0o700 else {
            return nil
        }
        return directory
    }

    public func run(_ invocation: SSHInvocation) async throws -> CommandResult {
        try await self.semaphore.acquire()
        let runner = ProcessRunner(
            executableURL: self.executableURL,
            arguments: self.arguments(for: invocation),
            standardInput: invocation.standardInput,
            commandName: invocation.commandName,
            timeout: invocation.timeout
        )
        do {
            let result = try await runner.run()
            await self.semaphore.release()
            return result
        }
        catch {
            await self.semaphore.release()
            throw error
        }
    }

    /// The full ssh argument list. Remote arguments stay separate; they have all passed `Validation`.
    public func arguments(for invocation: SSHInvocation) -> [String] {
        var arguments = [
            "-T",
            "-o", "BatchMode=yes",
            "-o", "ConnectTimeout=10",
            "-o", "ServerAliveInterval=15",
            "-o", "ServerAliveCountMax=2"
        ]
        if let controlPath = self.controlPath() {
            arguments += ["-o", "ControlMaster=auto", "-o", "ControlPath=\(controlPath)", "-o", "ControlPersist=60"]
        }
        else {
            arguments += ["-o", "ControlMaster=no"]
        }
        arguments += ["-p", String(invocation.settings.port), invocation.settings.destination]
        arguments += invocation.remoteArguments
        return arguments
    }

    private func controlPath() -> String? {
        guard let controlDirectory = self.controlDirectory else {
            return nil
        }
        let directory = controlDirectory.path
        let expandedLength = directory.utf8.count + "/cm-".utf8.count + Self.expandedControlHashLength
        guard expandedLength <= Self.maximumControlPathLength else {
            return nil
        }
        return directory + "/cm-%C"
    }
}
