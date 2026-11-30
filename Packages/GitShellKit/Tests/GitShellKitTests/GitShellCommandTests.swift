import Foundation
import Testing

@testable import GitShellKit

struct GitShellCommandTests {
    @Test(arguments: [
        (GitShellCommand.protocolVersion, ["protocol"]),
        (.list, ["list"]),
        (.create(name: "slopctl"), ["create", "slopctl"]),
        (.delete(name: "slopctl"), ["delete", "slopctl"]),
        (.rename(from: "old", to: "new"), ["rename", "old", "new"]),
        (.describe(name: "slopctl", description: "Text with spaces"), ["describe", "slopctl"]),
        (.setHead(name: "slopctl", branch: "develop"), ["set-head", "slopctl", "develop"]),
        (.refs(name: "slopctl"), ["refs", "slopctl"]),
        (.log(name: "slopctl", revision: nil, count: nil), ["log", "slopctl"]),
        (.log(name: "slopctl", revision: "refs/heads/main", count: 50), ["log", "slopctl", "refs/heads/main", "50"]),
        (.log(name: "slopctl", revision: nil, count: 100), ["log", "slopctl", "HEAD", "100"]),
        (.mirror(name: "swift", url: "github.com/apple/swift/"), ["mirror", "swift", "https://github.com/apple/swift"]),
        (.sync(name: "swift"), ["sync", "swift"]),
        (.mirrorStatus(name: "swift"), ["mirror-status", "swift"]),
        (.detach(name: "swift"), ["detach", "swift"])
    ])
    func argumentLists(command: GitShellCommand, expected: [String]) throws {
        #expect(try command.remoteArguments() == expected)
    }

    @Test func onlyDescribeHasStandardInput() {
        #expect(GitShellCommand.describe(name: "a", description: "Hello\tworld").standardInput == Data("Hello\tworld\n".utf8))
        #expect(GitShellCommand.create(name: "a").standardInput == nil)
        #expect(GitShellCommand.list.standardInput == nil)
    }

    @Test func timeouts() {
        #expect(GitShellCommand.list.timeout == 30)
        #expect(GitShellCommand.sync(name: "a").timeout == 660)
        #expect(GitShellCommand.mirror(name: "a", url: "github.com/o/a").timeout == nil)
    }

    @Test(arguments: [
        GitShellCommand.create(name: "bad/name"),
        .rename(from: "ok", to: "-x"),
        .setHead(name: "ok", branch: "--force"),
        .setHead(name: "ok", branch: "two words"),
        .log(name: "ok", revision: "-p", count: nil),
        .log(name: "ok", revision: nil, count: 0),
        .log(name: "ok", revision: nil, count: 1_001),
        .mirror(name: "ok", url: "https://gitlab.com/o/r")
    ])
    func invalidArgumentsThrow(command: GitShellCommand) {
        #expect(throws: GitShellError.self) {
            try command.remoteArguments()
        }
    }

    @Test func clientValidatesBeforeCallingTransport() async throws {
        let transport = RecordingTransport()
        let client = GitShellClient(settings: .standard, transport: transport)
        await #expect(throws: GitShellError.self) {
            try await client.create("foo.git")
        }
        #expect(transport.invocations.isEmpty == true)
    }

    @Test func clientSendsDescriptionOnStandardInput() async throws {
        let transport = RecordingTransport()
        let client = GitShellClient(settings: .standard, transport: transport)
        try await client.describe("slopctl", description: "A “tool”")
        let invocation = try #require(transport.invocations.first)
        #expect(invocation.remoteArguments == ["describe", "slopctl"])
        #expect(invocation.standardInput == Data("A “tool”\n".utf8))
        #expect(invocation.timeout == 30)
        #expect(invocation.settings == .standard)
    }

    @Test func clientMapsServerError() async throws {
        let transport = RecordingTransport(standardError: "error\texists\tslopctl already exists\n", exitStatus: 5)
        let client = GitShellClient(settings: .standard, transport: transport)
        await #expect(throws: GitShellError.server(code: .exists, message: "slopctl already exists")) {
            try await client.create("slopctl")
        }
    }

    @Test func clientParsesList() async throws {
        let transport = RecordingTransport(standardOutput: String(decoding: try Fixture.data("list.txt"), as: UTF8.self))
        let client = GitShellClient(settings: .standard, transport: transport)
        let repositories = try await client.list()
        #expect(repositories.count == 4)
    }
}
