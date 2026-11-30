/// One async method per protocol command. `GitShellClient` is the real implementation;
/// the app's store tests use a fake.
public protocol GitShellClientProtocol: Sendable {
    func protocolVersion() async throws -> String
    func list() async throws -> [Repository]
    func create(_ name: String) async throws -> Void
    func delete(_ name: String) async throws -> Void
    func rename(_ name: String, to newName: String) async throws -> Void
    func describe(_ name: String, description: String) async throws -> Void
    func setHead(of name: String, branch: String) async throws -> Void
    func refs(of name: String) async throws -> [Ref]
    func log(of name: String, revision: String?, count: Int?) async throws -> [Commit]
    func mirror(_ name: String, from url: String) async throws -> Void
    func sync(_ name: String) async throws -> Void
    func mirrorStatus(of name: String) async throws -> MirrorStatus
    func detach(_ name: String) async throws -> Void
}
