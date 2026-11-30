import Foundation
import GitShellKit

/// An in-memory server for the store tests. Calls can be held until a test releases them.
actor FakeGitShellClient: GitShellClientProtocol {
    private(set) var calls: [String] = []
    private var repositories: [Repository]
    private var refsByName: [String: [Ref]] = [:]
    private var commitCount = 50
    private var version = "1"
    private var failures: [String: GitShellError] = [:]
    private var heldCalls: Set<String> = []
    private var heldContinuations: [String: [CheckedContinuation<Void, Never>]] = [:]
    private var callWaiters: [String: [CheckedContinuation<Void, Never>]] = [:]

    init(repositories: [Repository]) {
        self.repositories = repositories
    }

    // MARK: - Test controls

    func setRefs(_ refs: [Ref], for name: String) -> Void {
        self.refsByName[name] = refs
    }

    func setCommitCount(_ count: Int) -> Void {
        self.commitCount = count
    }

    func setProtocolVersion(_ version: String) -> Void {
        self.version = version
    }

    /// Makes every call whose key (for example `"refs a"`) matches throw `error`.
    func fail(_ key: String, with error: GitShellError?) -> Void {
        self.failures[key] = error
    }

    /// Calls with this key wait until `release(_:)`.
    func hold(_ key: String) -> Void {
        self.heldCalls.insert(key)
    }

    func release(_ key: String) -> Void {
        self.heldCalls.remove(key)
        let continuations = self.heldContinuations.removeValue(forKey: key) ?? []
        for continuation in continuations {
            continuation.resume()
        }
    }

    /// Returns once a call with this key has started.
    func waitForCall(_ key: String) async -> Void {
        if self.calls.contains(key) == true {
            return
        }
        await withCheckedContinuation { continuation in
            self.callWaiters[key, default: []].append(continuation)
        }
    }

    // MARK: - GitShellClientProtocol

    func protocolVersion() async throws -> String {
        try await self.record("protocol")
        return self.version
    }

    func list() async throws -> [Repository] {
        try await self.record("list")
        return self.repositories
    }

    func create(_ name: String) async throws -> Void {
        try await self.record("create \(name)")
        self.repositories.append(Self.repository(name))
        self.sortRepositories()
    }

    func delete(_ name: String) async throws -> Void {
        try await self.record("delete \(name)")
        self.repositories.removeAll { $0.name == name }
    }

    func rename(_ name: String, to newName: String) async throws -> Void {
        try await self.record("rename \(name) \(newName)")
        guard let index = self.repositories.firstIndex(where: { $0.name == name }) else {
            throw GitShellError.server(code: .notFound, message: "\(name) not found")
        }
        let old = self.repositories[index]
        self.repositories[index] = Repository(
            name: newName,
            defaultBranch: old.defaultBranch,
            lastChange: old.lastChange,
            sizeKiB: old.sizeKiB,
            mirror: old.mirror,
            description: old.description
        )
        self.sortRepositories()
    }

    func describe(_ name: String, description: String) async throws -> Void {
        try await self.record("describe \(name)")
    }

    func setHead(of name: String, branch: String) async throws -> Void {
        try await self.record("set-head \(name) \(branch)")
    }

    func refs(of name: String) async throws -> [Ref] {
        try await self.record("refs \(name)")
        return self.refsByName[name] ?? Self.defaultRefs
    }

    func log(of name: String, revision: String?, count: Int?) async throws -> [Commit] {
        try await self.record("log \(name) \(revision ?? "HEAD") \(count ?? 50)")
        let total = min(count ?? 50, self.commitCount)
        return (0 ..< total).map { index in
            return Commit(
                hash: String(format: "%040x", index), parents: [], date: Date(timeIntervalSince1970: TimeInterval(1_000 - index)), author: "A",
                subject: "\(name) \(index)")
        }
    }

    func mirror(_ name: String, from url: String) async throws -> Void {
        try await self.record("mirror \(name)")
        self.repositories.append(Self.repository(name))
        self.sortRepositories()
    }

    func sync(_ name: String) async throws -> Void {
        try await self.record("sync \(name)")
    }

    func mirrorStatus(of name: String) async throws -> MirrorStatus {
        try await self.record("mirror-status \(name)")
        return MirrorStatus(upstream: Self.upstream, lastSuccessfulSync: nil, lastAttemptFailed: false, message: "")
    }

    func detach(_ name: String) async throws -> Void {
        try await self.record("detach \(name)")
    }

    // MARK: - Helpers

    static let upstream = URL(fileURLWithPath: "/github/o/r.git")

    static let defaultRefs = [
        Ref(kind: .branch, fullName: "refs/heads/develop", name: "develop", commit: String(repeating: "d", count: 40), date: nil, subject: "d"),
        Ref(kind: .branch, fullName: "refs/heads/main", name: "main", commit: String(repeating: "a", count: 40), date: nil, subject: "m"),
        Ref(kind: .tag, fullName: "refs/tags/v1", name: "v1", commit: String(repeating: "b", count: 40), date: nil, subject: "t")
    ]

    static func repository(_ name: String, mirror: Bool = false) -> Repository {
        var info: MirrorInfo?
        if mirror == true {
            info = MirrorInfo(upstream: Self.upstream, lastSuccessfulSync: nil, lastAttemptFailed: false)
        }
        return Repository(name: name, defaultBranch: "main", lastChange: nil, sizeKiB: 1, mirror: info, description: "")
    }

    private func sortRepositories() -> Void {
        self.repositories.sort { $0.name < $1.name }
    }

    private func record(_ key: String) async throws -> Void {
        self.calls.append(key)
        let waiters = self.callWaiters.removeValue(forKey: key) ?? []
        for waiter in waiters {
            waiter.resume()
        }
        if self.heldCalls.contains(key) == true {
            await withCheckedContinuation { continuation in
                self.heldContinuations[key, default: []].append(continuation)
            }
        }
        // Like the real transport, a cancelled call ends with CancellationError.
        try Task.checkCancellation()
        let command = String(key.split(separator: " ").first ?? "")
        if let failure = self.failures[key] ?? self.failures[command] {
            throw failure
        }
    }
}
