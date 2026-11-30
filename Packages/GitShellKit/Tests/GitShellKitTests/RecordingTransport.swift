import Foundation
import Synchronization

@testable import GitShellKit

/// A fake transport that records every invocation and returns a fixed result.
final class RecordingTransport: SSHTransport {
    private let invocationList = Mutex<[SSHInvocation]>([])
    private let result: CommandResult

    var invocations: [SSHInvocation] {
        return self.invocationList.withLock { $0 }
    }

    init(standardOutput: String = "", standardError: String = "", exitStatus: Int32 = 0) {
        self.result = CommandResult(standardOutput: Data(standardOutput.utf8), standardError: Data(standardError.utf8), exitStatus: exitStatus)
    }

    func run(_ invocation: SSHInvocation) async throws -> CommandResult {
        self.invocationList.withLock { $0.append(invocation) }
        return self.result
    }
}
