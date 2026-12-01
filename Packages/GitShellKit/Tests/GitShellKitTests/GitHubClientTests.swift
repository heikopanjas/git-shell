import Foundation
import GitShellKit
import Testing

/// FR-18: the Mirror sheet's description comes from GitHub's REST API. The loader is replaced, so no network is used.
struct GitHubClientTests {
    private static func client(status: Int, body: String) -> GitHubClient {
        return GitHubClient { request in
            #expect(request.url?.absoluteString == "https://api.github.com/repos/apple/swift")
            let url = try #require(request.url)
            let response = try #require(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            return (Data(body.utf8), response)
        }
    }

    @Test(arguments: [
        (#"{"name":"swift","description":"  The Swift Programming Language \n"}"#, "The Swift Programming Language"),
        (#"{"name":"swift","description":null}"#, ""),
        (#"{"name":"swift"}"#, "")
    ])
    func readsDescription(body: String, description: String) async throws {
        let client = Self.client(status: 200, body: body)
        #expect(try await client.description(ofGitHubURL: "github.com/apple/swift.git/") == description)
    }

    @Test func failedResponseThrows() async {
        let client = Self.client(status: 404, body: #"{"message":"Not Found"}"#)
        await #expect(throws: URLError.self) {
            try await client.description(ofGitHubURL: "https://github.com/apple/swift")
        }
    }

    @Test func invalidURLThrowsWithoutRequest() async {
        let client = GitHubClient { _ in
            Issue.record("no request expected for an invalid URL")
            throw URLError(.cancelled)
        }
        await #expect(throws: URLError.self) {
            try await client.description(ofGitHubURL: "https://gitlab.com/o/r")
        }
    }
}
