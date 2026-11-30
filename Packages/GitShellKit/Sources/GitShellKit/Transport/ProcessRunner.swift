import Foundation
import Synchronization

/// Runs one process to completion: reads stdout and stderr concurrently, writes stdin,
/// and handles timeout and cancellation with SIGTERM followed by SIGKILL after 2 s (spec section 6).
final class ProcessRunner: Sendable {
    private enum StopReason {
        case timeout
        case cancelled
    }

    private struct State {
        var continuation: CheckedContinuation<CommandResult, any Error>?
        var standardOutput = Data()
        var standardError = Data()
        var outputClosed = false
        var errorClosed = false
        var exitStatus: Int32?
        var launched = false
        var finished = false
        var stopReason: StopReason?
    }

    private static let killDelay: TimeInterval = 2

    private let process: Process
    private let outputPipe = Pipe()
    private let errorPipe = Pipe()
    private let inputPipe: Pipe?
    private let standardInput: Data?
    private let commandName: String
    private let timeout: TimeInterval?
    private let state = Mutex(State())

    init(executableURL: URL, arguments: [String], standardInput: Data?, commandName: String, timeout: TimeInterval?) {
        self.process = Process()
        self.process.executableURL = executableURL
        self.process.arguments = arguments
        self.standardInput = standardInput
        self.commandName = commandName
        self.timeout = timeout
        if standardInput != nil {
            self.inputPipe = Pipe()
        }
        else {
            self.inputPipe = nil
        }
    }

    func run() async throws -> CommandResult {
        return try await withTaskCancellationHandler {
            return try await withCheckedThrowingContinuation { continuation in
                self.start(continuation: continuation)
            }
        } onCancel: {
            self.stop(reason: .cancelled)
        }
    }

    // MARK: - Lifecycle

    private func start(continuation: CheckedContinuation<CommandResult, any Error>) -> Void {
        self.process.standardOutput = self.outputPipe
        self.process.standardError = self.errorPipe
        if let inputPipe = self.inputPipe {
            self.process.standardInput = inputPipe
        }
        else {
            self.process.standardInput = FileHandle.nullDevice
        }
        self.outputPipe.fileHandleForReading.readabilityHandler = { handle in
            self.receive(handle.availableData, isError: false)
        }
        self.errorPipe.fileHandleForReading.readabilityHandler = { handle in
            self.receive(handle.availableData, isError: true)
        }
        self.process.terminationHandler = { process in
            self.terminated(status: process.terminationStatus)
        }

        let launchError: (any Error)? = self.state.withLock { state in
            if state.stopReason != nil {
                // Cancelled before the process started.
                state.finished = true
                return CancellationError()
            }
            state.continuation = continuation
            do {
                try self.process.run()
                state.launched = true
                return nil
            }
            catch {
                state.continuation = nil
                state.finished = true
                return GitShellError.unexpected(exitStatus: -1, stderr: error.localizedDescription)
            }
        }
        if let launchError {
            self.detachReaders()
            continuation.resume(throwing: launchError)
            return
        }
        self.writeStandardInput()
        if let timeout = self.timeout {
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                self.stop(reason: .timeout)
            }
        }
    }

    private func writeStandardInput() -> Void {
        guard let inputPipe = self.inputPipe else {
            return
        }
        let data = self.standardInput ?? Data()
        DispatchQueue.global().async {
            // SIGPIPE is ignored (see ProcessSSHTransport), so a process that exits early makes this throw instead of crashing.
            try? inputPipe.fileHandleForWriting.write(contentsOf: data)
            try? inputPipe.fileHandleForWriting.close()
        }
    }

    /// Sends SIGTERM, then SIGKILL if the process is still running 2 s later.
    private func stop(reason: StopReason) -> Void {
        let shouldTerminate = self.state.withLock { state in
            if state.finished == true {
                return false
            }
            if state.stopReason == nil {
                state.stopReason = reason
            }
            if state.launched == false {
                return false
            }
            return state.exitStatus == nil
        }
        guard shouldTerminate == true else {
            return
        }
        self.process.terminate()
        let pid = self.process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + Self.killDelay) {
            let stillRunning = self.state.withLock { state in
                return state.exitStatus == nil
            }
            if stillRunning == true {
                kill(pid, SIGKILL)
            }
        }
    }

    // MARK: - Events

    private func receive(_ data: Data, isError: Bool) -> Void {
        if data.isEmpty == true {
            if isError == true {
                self.errorPipe.fileHandleForReading.readabilityHandler = nil
            }
            else {
                self.outputPipe.fileHandleForReading.readabilityHandler = nil
            }
        }
        let completion = self.state.withLock { state in
            if data.isEmpty == true {
                if isError == true {
                    state.errorClosed = true
                }
                else {
                    state.outputClosed = true
                }
            }
            else if isError == true {
                state.standardError.append(data)
            }
            else {
                state.standardOutput.append(data)
            }
            return self.takeCompletion(&state)
        }
        self.finish(completion)
    }

    private func terminated(status: Int32) -> Void {
        let completion = self.state.withLock { state in
            state.exitStatus = status
            return self.takeCompletion(&state)
        }
        self.finish(completion)
    }

    /// Returns the continuation and its outcome once the command is complete, exactly once.
    /// A stopped process completes on termination without waiting for EOF, because a child may still hold the pipes open.
    private func takeCompletion(_ state: inout State) -> (CheckedContinuation<CommandResult, any Error>, Result<CommandResult, any Error>)? {
        guard let exitStatus = state.exitStatus else {
            return nil
        }
        guard let continuation = state.continuation else {
            return nil
        }
        let outcome: Result<CommandResult, any Error>
        if let reason = state.stopReason {
            switch reason {
                case .timeout:
                    outcome = .failure(GitShellError.timeout(command: self.commandName))
                case .cancelled:
                    outcome = .failure(CancellationError())
            }
        }
        else {
            guard state.outputClosed == true else {
                return nil
            }
            guard state.errorClosed == true else {
                return nil
            }
            outcome = .success(CommandResult(standardOutput: state.standardOutput, standardError: state.standardError, exitStatus: exitStatus))
        }
        state.continuation = nil
        state.finished = true
        return (continuation, outcome)
    }

    private func finish(_ completion: (CheckedContinuation<CommandResult, any Error>, Result<CommandResult, any Error>)?) -> Void {
        guard let (continuation, outcome) = completion else {
            return
        }
        self.detachReaders()
        continuation.resume(with: outcome)
    }

    private func detachReaders() -> Void {
        self.outputPipe.fileHandleForReading.readabilityHandler = nil
        self.errorPipe.fileHandleForReading.readabilityHandler = nil
    }
}
