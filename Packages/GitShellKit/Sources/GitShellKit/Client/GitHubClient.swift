import Foundation

/// Reads a public repository's description from GitHub's REST API to prefill the Mirror sheet (FR-18).
/// The app's only network access outside ssh: one unauthenticated GET, no credentials, no state.
public struct GitHubClient: Sendable {
    public typealias Loader = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private static let apiBase = "https://api.github.com/repos/"
    private static let timeout: TimeInterval = 10

    private let load: Loader

    /// `load` performs the request; tests replace it so they need no network.
    public init(
        load: @escaping Loader = { request in
            return try await URLSession.shared.data(for: request)
        }
    ) {
        self.load = load
    }

    /// The trimmed description of the repository at a GitHub URL; empty when it has none.
    /// Throws for an invalid URL, a response other than 200 or a body that isn't a repository.
    public func description(ofGitHubURL url: String) async throws -> String {
        guard let path = Validation.gitHubRepositoryPath(url) else {
            throw URLError(.badURL)
        }
        guard let apiURL = URL(string: Self.apiBase + path) else {
            throw URLError(.badURL)
        }
        var request = URLRequest(url: apiURL, timeoutInterval: Self.timeout)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await self.load(request)
        if (response as? HTTPURLResponse)?.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        let repository = try JSONDecoder().decode(Payload.self, from: data)
        return repository.description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    /// The one field read from GitHub's repository object; `null` when the repository has no description.
    private struct Payload: Decodable {
        let description: String?
    }
}
