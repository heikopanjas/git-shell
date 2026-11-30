import Foundation

/// Combines command, transport and parser. Holds no state.
public struct GitShellClient: GitShellClientProtocol {
    public static let supportedProtocolVersion = "1"

    public let settings: ServerSettings
    private let transport: any SSHTransport

    public init(settings: ServerSettings, transport: any SSHTransport) {
        self.settings = settings
        self.transport = transport
    }

    public func protocolVersion() async throws -> String {
        return RecordParser.protocolVersion(from: try await self.run(.protocolVersion))
    }

    public func list() async throws -> [Repository] {
        return try RecordParser.repositories(from: try await self.run(.list))
    }

    public func create(_ name: String) async throws -> Void {
        _ = try await self.run(.create(name: name))
    }

    public func delete(_ name: String) async throws -> Void {
        _ = try await self.run(.delete(name: name))
    }

    public func rename(_ name: String, to newName: String) async throws -> Void {
        _ = try await self.run(.rename(from: name, to: newName))
    }

    public func describe(_ name: String, description: String) async throws -> Void {
        _ = try await self.run(.describe(name: name, description: description))
    }

    public func setHead(of name: String, branch: String) async throws -> Void {
        _ = try await self.run(.setHead(name: name, branch: branch))
    }

    public func refs(of name: String) async throws -> [Ref] {
        return try RecordParser.refs(from: try await self.run(.refs(name: name)))
    }

    public func log(of name: String, revision: String?, count: Int?) async throws -> [Commit] {
        return try RecordParser.commits(from: try await self.run(.log(name: name, revision: revision, count: count)))
    }

    public func mirror(_ name: String, from url: String) async throws -> Void {
        _ = try await self.run(.mirror(name: name, url: url))
    }

    public func sync(_ name: String) async throws -> Void {
        _ = try await self.run(.sync(name: name))
    }

    public func mirrorStatus(of name: String) async throws -> MirrorStatus {
        return try RecordParser.mirrorStatus(from: try await self.run(.mirrorStatus(name: name)))
    }

    public func detach(_ name: String) async throws -> Void {
        _ = try await self.run(.detach(name: name))
    }

    /// Validates, runs and maps errors; returns stdout on success.
    private func run(_ command: GitShellCommand) async throws -> Data {
        let invocation = SSHInvocation(
            settings: self.settings,
            remoteArguments: try command.remoteArguments(),
            standardInput: command.standardInput,
            timeout: command.timeout
        )
        let result = try await self.transport.run(invocation)
        if let error = RecordParser.error(from: result) {
            throw error
        }
        return result.standardOutput
    }
}
