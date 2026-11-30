import Foundation

/// The raw outcome of one finished command.
public struct CommandResult: Sendable, Hashable {
    public let standardOutput: Data
    public let standardError: Data
    public let exitStatus: Int32

    public init(standardOutput: Data, standardError: Data, exitStatus: Int32) {
        self.standardOutput = standardOutput
        self.standardError = standardError
        self.exitStatus = exitStatus
    }
}
