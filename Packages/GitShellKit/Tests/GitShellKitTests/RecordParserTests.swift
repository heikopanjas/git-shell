import Foundation
import Testing

@testable import GitShellKit

struct RecordParserTests {
    private static let hash1 = String(repeating: "1", count: 40)
    private static let hash2 = String(repeating: "2", count: 40)
    private static let hash3 = String(repeating: "3", count: 40)

    // MARK: - Repository

    @Test func parsesRepositoryFixture() throws {
        let repositories = try RecordParser.repositories(from: try Fixture.data("list.txt"))
        #expect(repositories.map(\.name) == ["empty", "slopctl", "swift", "broken"])

        let empty = repositories[0]
        #expect(empty.defaultBranch == nil)
        #expect(empty.lastChange == nil)
        #expect(empty.sizeKiB == 0)
        #expect(empty.mirror == nil)
        #expect(empty.description == "")

        let slopctl = repositories[1]
        #expect(slopctl.defaultBranch == "main")
        #expect(slopctl.lastChange == Date(timeIntervalSince1970: 1_764_500_000))
        #expect(slopctl.sizeKiB == 2_048)
        #expect(slopctl.isMirror == false)
        #expect(slopctl.description == "A tool\twith a tab")

        let swift = try #require(repositories[2].mirror)
        #expect(swift.upstream.absoluteString == "https://github.com/apple/swift.git")
        #expect(swift.webURL.absoluteString == "https://github.com/apple/swift")
        #expect(swift.lastSuccessfulSync == Date(timeIntervalSince1970: 1_764_490_000))
        #expect(swift.lastAttemptFailed == false)

        let broken = try #require(repositories[3].mirror)
        #expect(broken.lastAttemptFailed == true)
    }

    @Test func emptyOutputHasNoRecords() throws {
        #expect(try RecordParser.repositories(from: Data()).isEmpty == true)
        #expect(try RecordParser.refs(from: Data("\n".utf8)).isEmpty == true)
    }

    @Test func missingTrailingNewlineIsAccepted() throws {
        let data = Data("a\tmain\t1\t4\t\t\t\tdescription".utf8)
        let repositories = try RecordParser.repositories(from: data)
        #expect(repositories.map(\.description) == ["description"])
    }

    @Test func invalidUTF8IsReplaced() throws {
        var data = Data("\(Self.hash1)\t\t1\tAuthor\tBad ".utf8)
        data.append(contentsOf: [0xFF, 0xFE])
        data.append(Data("\n".utf8))
        let commits = try RecordParser.commits(from: data)
        #expect(commits.first?.subject == "Bad \u{FFFD}\u{FFFD}")
    }

    @Test(arguments: [
        "a\tmain\t1\t4\t\t\t",  // too few fields
        "a\tmain\tyesterday\t4\t\t\t\t",  // non-numeric date
        "a\tmain\t1\tbig\t\t\t\t",  // non-numeric size
        "a\tmain\t1\t4\t\t\tok\t",  // sync-state without upstream
        "a\tmain\t1\t4\thttps://github.com/o/a.git\t1\t\t",  // upstream without sync-state
        "a\tmain\t1\t4\thttps://github.com/o/a.git\t1\tfine\t"  // unknown sync-state
    ])
    func malformedRepositoryLineThrows(line: String) throws {
        #expect(throws: GitShellError.malformedOutput(command: "list", line: line)) {
            try RecordParser.repositories(from: Data((line + "\n").utf8))
        }
    }

    // MARK: - Ref

    @Test func parsesRefsAndSkipsOtherPrefixes() throws {
        let refs = try RecordParser.refs(from: try Fixture.data("refs.txt"))
        #expect(refs.map(\.fullName) == ["refs/heads/main", "refs/heads/feature/x", "refs/tags/v1.0"])
        #expect(refs.map(\.name) == ["main", "feature/x", "v1.0"])
        #expect(refs.map(\.kind) == [.branch, .branch, .tag])
        #expect(refs[0].commit == Self.hash1)
        #expect(refs[2].subject == "Release\t1.0")
    }

    @Test func refWithEmptyDateHasNoDate() throws {
        let refs = try RecordParser.refs(from: Data("refs/tags/v1\t\(Self.hash1)\t\t\n".utf8))
        #expect(refs.first?.date == nil)
        #expect(refs.first?.subject == "")
    }

    // MARK: - Commit

    @Test func parsesCommits() throws {
        let commits = try RecordParser.commits(from: try Fixture.data("log.txt"))
        #expect(commits.count == 3)
        #expect(commits[0].parents == [Self.hash2, Self.hash3])
        #expect(commits[0].isMerge == true)
        #expect(commits[0].subject == "Merge branch 'feature'")
        #expect(commits[1].parents == [Self.hash3])
        #expect(commits[1].isMerge == false)
        #expect(commits[2].parents.isEmpty == true)
        #expect(commits[2].date == Date(timeIntervalSince1970: 1_764_300_000))
    }

    @Test func commitWithoutDateThrows() throws {
        let line = "\(Self.hash1)\t\t\tAuthor\tSubject"
        #expect(throws: GitShellError.malformedOutput(command: "log", line: line)) {
            try RecordParser.commits(from: Data(line.utf8))
        }
    }

    // MARK: - MirrorStatus and protocol

    @Test func parsesMirrorStatus() throws {
        let status = try RecordParser.mirrorStatus(from: try Fixture.data("mirror-status.txt"))
        #expect(status.upstream.absoluteString == "https://github.com/o/broken.git")
        #expect(status.webURL.absoluteString == "https://github.com/o/broken")
        #expect(status.lastAttemptFailed == true)
        #expect(status.message == "fatal: repository not found\twith a tab")
    }

    @Test func mirrorStatusAfterSuccessHasEmptyMessage() throws {
        let status = try RecordParser.mirrorStatus(from: Data("https://github.com/o/r.git\t5\tok\t\n".utf8))
        #expect(status.lastAttemptFailed == false)
        #expect(status.lastSuccessfulSync == Date(timeIntervalSince1970: 5))
        #expect(status.message == "")
    }

    @Test func emptyMirrorStatusThrows() throws {
        #expect(throws: GitShellError.self) {
            try RecordParser.mirrorStatus(from: Data())
        }
    }

    @Test func protocolVersionIsTrimmed() {
        #expect(RecordParser.protocolVersion(from: Data(" 1\n".utf8)) == "1")
    }
}
