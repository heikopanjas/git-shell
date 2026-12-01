import Foundation
import Testing

@testable import GitShellKit

struct ProcessSSHTransportTests {
    private static func invocation(_ arguments: [String] = ["list"], standardInput: Data? = nil, timeout: TimeInterval? = 30) -> SSHInvocation {
        return SSHInvocation(settings: .standard, remoteArguments: arguments, standardInput: standardInput, timeout: timeout)
    }

    private static func lines(_ data: Data) -> [String] {
        return String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    }

    @Test func passesArgumentsAndOptions() async throws {
        let transport = ProcessSSHTransport(executableURL: try FakeSSH.make(), controlDirectory: nil)
        let result = try await transport.run(Self.invocation(["rename", "old", "new"]))
        #expect(result.exitStatus == 0)
        let arguments = Self.lines(result.standardOutput).filter { $0.hasPrefix("arg:") }.map { String($0.dropFirst(4)) }
        #expect(
            arguments == [
                "-T", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=2",
                "-o", "ControlMaster=no", "-p", "22", "git@git.example.com", "rename", "old", "new"
            ])
        #expect(Self.lines(result.standardOutput).last == "stdin:")
    }

    @Test func usesControlSocketWhenPathIsShort() throws {
        let directory = URL(fileURLWithPath: "/tmp/gs-\(UUID().uuidString.prefix(8))", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }
        let transport = ProcessSSHTransport(executableURL: try FakeSSH.make(), controlDirectory: directory)
        let arguments = transport.arguments(for: Self.invocation())
        #expect(arguments.contains("ControlPath=\(directory.path)/cm-%C") == true)
        #expect(arguments.contains("ControlPersist=60") == true)
        let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
        #expect((attributes[.posixPermissions] as? Int) == 0o700)
    }

    /// ssh first binds to `<path>.<16 characters>`, so the expanded path may use at most 86 of the 104 bytes.
    @Test(arguments: [(ProcessSSHTransport.maximumControlPathLength, true), (ProcessSSHTransport.maximumControlPathLength + 1, false)])
    func controlSocketPathLimit(expandedLength: Int, shared: Bool) throws {
        // "/tmp/" + name + "/cm-" + 40-character hash
        let name = String(repeating: "g", count: expandedLength - 5 - 4 - 40)
        let directory = URL(fileURLWithPath: "/tmp/" + name, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }
        let transport = ProcessSSHTransport(executableURL: try FakeSSH.make(), controlDirectory: directory)
        let arguments = transport.arguments(for: Self.invocation())
        #expect(arguments.contains("ControlMaster=auto") == shared)
        #expect(arguments.contains("ControlMaster=no") == (shared == false))
    }

    @Test func refusesControlDirectoryWithOpenPermissions() throws {
        let directory = URL(fileURLWithPath: "/tmp/gs-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o755])
        defer {
            try? FileManager.default.removeItem(at: directory)
        }
        #expect(ProcessSSHTransport.preparedControlDirectory(directory) == nil)
    }

    @Test func refusesControlDirectoryThatIsASymlink() throws {
        let target = URL(fileURLWithPath: "/tmp/gs-\(UUID().uuidString.prefix(8))", isDirectory: true)
        let link = URL(fileURLWithPath: "/tmp/gs-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        defer {
            try? FileManager.default.removeItem(at: link)
            try? FileManager.default.removeItem(at: target)
        }
        #expect(ProcessSSHTransport.preparedControlDirectory(link) == nil)
    }

    @Test func defaultControlDirectoryFitsTheLimit() throws {
        let directory = try #require(ProcessSSHTransport.defaultControlDirectory())
        #expect(directory.path == "/tmp/gitshell-\(getuid())")
        #expect(directory.path.utf8.count + 4 + 40 <= ProcessSSHTransport.maximumControlPathLength)
    }

    @Test func writesStandardInput() async throws {
        let transport = ProcessSSHTransport(executableURL: try FakeSSH.make(), controlDirectory: nil)
        let result = try await transport.run(Self.invocation(["describe", "a"], standardInput: Data("Hello, world\n".utf8)))
        #expect(String(decoding: result.standardOutput, as: UTF8.self).hasSuffix("stdin:Hello, world\n") == true)
    }

    @Test func passesExitStatusAndStderr() async throws {
        let fake = try FakeSSH.make(environment: ["FAKE_SSH_EXIT": "4", "FAKE_SSH_STDERR": "error\tnot-found\tno such repository"])
        let transport = ProcessSSHTransport(executableURL: fake, controlDirectory: nil)
        let result = try await transport.run(Self.invocation())
        #expect(result.exitStatus == 4)
        #expect(String(decoding: result.standardError, as: UTF8.self) == "error\tnot-found\tno such repository\n")
    }

    @Test(.timeLimit(.minutes(1)))
    func largeOutputOnBothPipesDoesNotDeadlock() async throws {
        let size = 5 * 1_024 * 1_024
        let fake = try FakeSSH.make(environment: ["FAKE_SSH_STDOUT_BYTES": String(size), "FAKE_SSH_STDERR_BYTES": String(size)])
        let transport = ProcessSSHTransport(executableURL: fake, controlDirectory: nil)
        let result = try await transport.run(Self.invocation())
        #expect(result.standardOutput.count == size)
        #expect(result.standardError.count == size)
    }

    @Test func timeoutTerminatesProcess() async throws {
        let transport = ProcessSSHTransport(executableURL: try FakeSSH.make(environment: ["FAKE_SSH_SLEEP": "30"]), controlDirectory: nil)
        let start = ContinuousClock.now
        await #expect(throws: GitShellError.timeout(command: "list")) {
            try await transport.run(Self.invocation(timeout: 0.5))
        }
        #expect(ContinuousClock.now - start < .seconds(2))
    }

    /// Timeout and cancellation share one stop path: SIGTERM, then SIGKILL 2 s later.
    /// The process is stopped only after the fake reports its trap is installed, so a loaded machine can't fake a pass or a failure.
    @Test(.timeLimit(.minutes(1)))
    func processThatIgnoresTermIsKilledAfterTwoSeconds() async throws {
        let ready = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ready-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: ready)
        }
        let fake = try FakeSSH.make(environment: ["FAKE_SSH_SLEEP": "30", "FAKE_SSH_IGNORE_TERM": "1", "FAKE_SSH_READY_FILE": ready.path])
        let transport = ProcessSSHTransport(executableURL: fake, controlDirectory: nil)
        let task = Task {
            return try await transport.run(Self.invocation(timeout: nil))
        }
        while FileManager.default.fileExists(atPath: ready.path) == false {
            try await Task.sleep(for: .milliseconds(20))
        }
        let start = ContinuousClock.now
        task.cancel()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
        let elapsed = ContinuousClock.now - start
        #expect(elapsed >= .seconds(1.9))
        #expect(elapsed < .seconds(6))
    }

    @Test func cancellationEndsProcess() async throws {
        let transport = ProcessSSHTransport(executableURL: try FakeSSH.make(environment: ["FAKE_SSH_SLEEP": "30"]), controlDirectory: nil)
        let start = ContinuousClock.now
        let task = Task {
            return try await transport.run(Self.invocation(timeout: nil))
        }
        try await Task.sleep(for: .milliseconds(300))
        task.cancel()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
        #expect(ContinuousClock.now - start < .seconds(3))
    }

    @Test func atMostFourProcessesRunAtOnce() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("concurrency-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: directory)
        }
        let transport = ProcessSSHTransport(
            executableURL: try FakeSSH.make(environment: ["FAKE_SSH_CONCURRENCY_DIR": directory.path]), controlDirectory: nil)
        try await withThrowingTaskGroup(of: CommandResult.self) { group in
            for _ in 0 ..< 10 {
                group.addTask {
                    return try await transport.run(Self.invocation())
                }
            }
            for try await result in group {
                #expect(result.exitStatus == 0)
            }
        }
        let counts = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("count.") }
            .compactMap { name in
                return Int(
                    try String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
        #expect(counts.count == 10)
        #expect((counts.max() ?? 0) <= 4)
        #expect((counts.max() ?? 0) >= 2)
    }
}
