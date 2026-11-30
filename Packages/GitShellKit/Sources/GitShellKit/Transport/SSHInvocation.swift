import Foundation

/// Everything a transport needs to run one remote command.
public struct SSHInvocation: Sendable, Hashable {
    public let settings: ServerSettings
    /// The command word followed by its validated arguments.
    public let remoteArguments: [String]
    public let standardInput: Data?
    /// `nil` means no timeout.
    public let timeout: TimeInterval?

    public var commandName: String {
        return self.remoteArguments.first ?? ""
    }

    public init(settings: ServerSettings, remoteArguments: [String], standardInput: Data?, timeout: TimeInterval?) {
        self.settings = settings
        self.remoteArguments = remoteArguments
        self.standardInput = standardInput
        self.timeout = timeout
    }
}
