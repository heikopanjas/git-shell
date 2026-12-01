import Foundation
import Testing

@testable import GitShellKit

struct ErrorMappingTests {
    private static func result(exit: Int32, stderr: String) -> CommandResult {
        return CommandResult(standardOutput: Data(), standardError: Data(stderr.utf8), exitStatus: exit)
    }

    @Test func exitZeroIsSuccess() {
        #expect(RecordParser.error(from: Self.result(exit: 0, stderr: "noise")) == nil)
    }

    @Test(arguments: [
        (Int32(2), "usage", ServerErrorCode.usage),
        (3, "invalid-name", .invalidName),
        (3, "invalid-ref", .invalidRef),
        (3, "invalid-rev", .invalidRev),
        (3, "invalid-count", .invalidCount),
        (3, "invalid-url", .invalidURL),
        (4, "not-found", .notFound),
        (5, "exists", .exists),
        (6, "not-mirror", .notMirror),
        (6, "is-mirror", .isMirror),
        (7, "sync-failed", .syncFailed),
        (3, "brand-new", .unknown)
    ])
    func serverErrorCodes(exit: Int32, code: String, expected: ServerErrorCode) {
        let error = RecordParser.error(from: Self.result(exit: exit, stderr: "error\t\(code)\tSomething\twent wrong\n"))
        #expect(error == .server(code: expected, message: "Something\twent wrong"))
    }

    @Test func exit255IsConnectionError() {
        let error = RecordParser.error(
            from: Self.result(exit: 255, stderr: "ssh: connect to host git.example.com port 22: Connection refused\r\n"))
        #expect(error == .connection(message: "ssh: connect to host git.example.com port 22: Connection refused"))
    }

    @Test func exit1WithRawGitStderrIsUnexpected() {
        let error = RecordParser.error(from: Self.result(exit: 1, stderr: "fatal: bad object\n"))
        #expect(error == .unexpected(exitStatus: 1, stderr: "fatal: bad object"))
    }

    @Test func errorLineAfterOtherStderrLines() {
        let error = RecordParser.error(from: Self.result(exit: 5, stderr: "warning: something\nerror\texists\tslopctl already exists\n"))
        #expect(error == .server(code: .exists, message: "slopctl already exists"))
    }

    @Test func emptyStderrIsUnexpected() {
        let error = RecordParser.error(from: Self.result(exit: 1, stderr: ""))
        #expect(error == .unexpected(exitStatus: 1, stderr: ""))
        #expect(error?.localizedDescription == "The command failed with exit status 1.")
    }

    @Test func descriptionIsTheMessageWithoutCode() {
        let error = GitShellError.server(code: .exists, message: "slopctl already exists")
        #expect(error.localizedDescription == "slopctl already exists")
    }
}
