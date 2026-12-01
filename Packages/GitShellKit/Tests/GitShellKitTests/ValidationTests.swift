import Testing

@testable import GitShellKit

struct ValidationTests {
    @Test(arguments: ["slopctl", "a", "_x", "v1.2", "A-b_c.d", "0"])
    func validNames(name: String) {
        #expect(Validation.repositoryNameProblem(name) == nil)
    }

    @Test(arguments: [
        ("bad/name", RepositoryNameProblem.invalidCharacters),
        ("../x", .leadingDotOrHyphen),
        ("foo.git", .gitSuffix),
        ("-x", .leadingDotOrHyphen),
        (".hidden", .leadingDotOrHyphen),
        ("a b", .invalidCharacters),
        ("", .empty),
        ("ümlaut", .invalidCharacters)
    ])
    func invalidNames(name: String, problem: RepositoryNameProblem) {
        #expect(Validation.repositoryNameProblem(name) == problem)
    }

    @Test(arguments: [
        ("github.com/o/r", "https://github.com/o/r"),
        ("https://github.com/o/r.git", "https://github.com/o/r.git"),
        ("https://github.com/o/r/", "https://github.com/o/r"),
        ("  https://github.com/apple/swift-format  ", "https://github.com/apple/swift-format")
    ])
    func validURLs(input: String, normalized: String) {
        #expect(Validation.normalizedGitHubURL(input) == normalized)
    }

    @Test(arguments: [
        "https://gitlab.com/o/r",
        "https://github.com/a",
        "https://github.com/a/b/c",
        "https://github.com/--upload-pack=x/b",
        "https://github.com/../etc",
        "http://github.com/o/r",
        "https://github.com/o/r//",
        "https://github.com/o/.git",
        "https://github.com/o/r b",
        ""
    ])
    func invalidURLs(input: String) {
        #expect(Validation.normalizedGitHubURL(input) == nil)
    }

    @Test(arguments: [
        ("https://github.com/apple/swift.git", "swift"),
        ("github.com/o/my.repo", "my.repo"),
        ("https://github.com/o/r/", "r")
    ])
    func nameSuggestion(input: String, name: String) {
        #expect(Validation.suggestedName(forGitHubURL: input) == name)
    }

    @Test(arguments: [
        ("https://github.com/apple/swift.git", "apple/swift"),
        ("github.com/o/my.repo/", "o/my.repo")
    ])
    func gitHubRepositoryPath(input: String, path: String) {
        #expect(Validation.gitHubRepositoryPath(input) == path)
    }

    @Test func safeRevisions() {
        #expect(Validation.isSafeRevision("refs/heads/feature/x") == true)
        #expect(Validation.isSafeRevision("HEAD~3") == true)
        #expect(Validation.isSafeRevision("") == false)
        #expect(Validation.isSafeRevision("-p") == false)
        #expect(Validation.isSafeRevision("a b") == false)
        #expect(Validation.isSafeRevision("a'b") == false)
    }

    @Test func serverSettingsRules() {
        #expect(ServerSettings.standard.isValid == true)
        #expect(ServerSettings.standard.cloneURL(for: "slopctl") == "git@git.example.com:repos/slopctl.git")
        #expect(ServerSettings(host: "a b", user: "git", port: 22, repositoryPath: "x").isValid == false)
        #expect(ServerSettings(host: "-oProxyCommand=x", user: "git", port: 22, repositoryPath: "x").isValid == false)
        #expect(ServerSettings(host: "h", user: "git", port: 0, repositoryPath: "x").isValid == false)
        #expect(ServerSettings(host: "h", user: "git", port: 65_536, repositoryPath: "x").isValid == false)
        #expect(ServerSettings(host: "h", user: "git", port: 22, repositoryPath: "/x").isValid == false)
        #expect(ServerSettings(host: "h", user: "git", port: 22, repositoryPath: "x/").isValid == false)
        #expect(ServerSettings(host: "h", user: "", port: 22, repositoryPath: "x").isValid == false)
    }
}
