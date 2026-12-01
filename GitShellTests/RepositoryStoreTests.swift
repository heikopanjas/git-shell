import Foundation
import GitShellKit
import Testing

@MainActor
struct RepositoryStoreTests {
    private let fake: FakeGitShellClient
    private let defaults: UserDefaults
    private let store: RepositoryStore

    init() throws {
        let fake = FakeGitShellClient(
            repositories: ["alpha", "beta", "gamma"].map { FakeGitShellClient.repository($0) } + [
                FakeGitShellClient.repository("mirror", mirror: true)
            ])
        let defaults = try #require(UserDefaults(suiteName: "RepositoryStoreTests-\(UUID().uuidString)"))
        self.fake = fake
        self.defaults = defaults
        self.store = RepositoryStore(defaults: defaults) { _ in
            return fake
        }
    }

    private func connect(selecting name: String? = nil) async -> Void {
        if let name {
            self.defaults.set(name, forKey: RepositoryStore.lastSelectionKey)
        }
        self.store.connect()
        await self.store.settle()
    }

    // MARK: - Connection

    @Test func connectChecksProtocolThenLists() async {
        await self.connect()
        #expect(self.store.connection == .connected)
        #expect(self.store.repositories.map(\.name) == ["alpha", "beta", "gamma", "mirror"])
        #expect(await self.fake.calls.prefix(2) == ["protocol", "list"])
        #expect(self.store.lastListDate != nil)
    }

    @Test func protocolMismatchBlocksEverything() async {
        await self.fake.setProtocolVersion("2")
        await self.connect()
        #expect(self.store.connection == .protocolMismatch("2"))
        #expect(self.store.repositories.isEmpty == true)
        #expect(self.store.canChange == false)
        #expect(self.store.createRepository(named: "x", description: "") == nil)
        #expect(await self.fake.calls == ["protocol"])
    }

    @Test func connectionErrorMovesToFailedState() async {
        await self.fake.fail("protocol", with: .connection(message: "Connection refused"))
        await self.connect()
        #expect(self.store.connection == .failed(.connection(message: "Connection refused")))
    }

    @Test func connectionLossWhileConnectedMovesToFailedState() async {
        await self.connect(selecting: "alpha")
        await self.fake.fail("list", with: .connection(message: "Broken pipe"))
        self.store.refresh()
        await self.store.settle()
        #expect(self.store.connection == .failed(.connection(message: "Broken pipe")))
        #expect(self.store.alerts.isEmpty == true)
    }

    // MARK: - Selection

    @Test func restoresLastSelectionAndSelectsDefaultBranch() async {
        await self.connect(selecting: "beta")
        #expect(self.store.selectedRepositoryName == "beta")
        #expect(self.store.refsState == .loaded)
        #expect(self.store.selectedRefName == "refs/heads/main")
        #expect(self.store.commits.count == 50)
        #expect(await self.fake.calls.contains("log beta refs/heads/main 50") == true)
    }

    @Test func selectionIsKeptAcrossRefresh() async {
        await self.connect(selecting: "gamma")
        self.store.selectRef(named: "refs/tags/v1")
        await self.store.settle()
        self.store.refresh()
        await self.store.settle()
        #expect(self.store.selectedRepositoryName == "gamma")
        #expect(self.store.selectedRefName == "refs/tags/v1")
    }

    @Test func selectionIsSavedForNextLaunch() async {
        await self.connect()
        self.store.selectRepository(named: "gamma")
        #expect(self.defaults.string(forKey: RepositoryStore.lastSelectionKey) == "gamma")
    }

    @Test func staleRefsResultIsDropped() async {
        await self.connect()
        await self.fake.setRefs([Ref(kind: .branch, fullName: "refs/heads/old", name: "old", commit: "", date: nil, subject: "")], for: "alpha")
        await self.fake.hold("refs alpha")
        self.store.selectRepository(named: "alpha")
        await self.fake.waitForCall("refs alpha")
        self.store.selectRepository(named: "beta")
        #expect(self.store.refs.isEmpty == true)
        await self.fake.release("refs alpha")
        await self.store.settle()
        #expect(self.store.selectedRepositoryName == "beta")
        #expect(self.store.refs == FakeGitShellClient.defaultRefs)
    }

    @Test func staleLogResultIsDropped() async {
        await self.connect(selecting: "alpha")
        await self.fake.hold("log alpha refs/tags/v1 50")
        self.store.selectRef(named: "refs/tags/v1")
        await self.fake.waitForCall("log alpha refs/tags/v1 50")
        self.store.selectRef(named: "refs/heads/develop")
        await self.fake.release("log alpha refs/tags/v1 50")
        await self.store.settle()
        #expect(self.store.selectedRefName == "refs/heads/develop")
        #expect(self.store.historyState == .loaded)
        #expect(await self.fake.calls.contains("log alpha refs/heads/develop 50") == true)
    }

    @Test func filterMatchesNameCaseInsensitively() async {
        await self.connect()
        self.store.filterText = "AL"
        #expect(self.store.visibleRepositories.map(\.name) == ["alpha"])
    }

    // MARK: - History paging

    @Test func loadMoreRaisesCountByFiftyAndStopsAtEnd() async {
        await self.fake.setCommitCount(120)
        await self.connect(selecting: "alpha")
        self.store.loadMoreCommits()
        await self.store.settle()
        #expect(self.store.commitLimit == 100)
        #expect(self.store.commits.count == 100)
        self.store.loadMoreCommits()
        await self.store.settle()
        #expect(self.store.commits.count == 120)
        self.store.loadMoreCommits()
        await self.store.settle()
        #expect(self.store.commitLimit == 150)
        #expect(self.store.hasReachedCommitLimit == false)
    }

    // MARK: - Changes

    @Test func createSelectsNewRepositoryAndDescribes() async {
        await self.connect(selecting: "alpha")
        let succeeded = await self.store.createRepository(named: "delta", description: "New")?.value
        await self.store.settle()
        #expect(succeeded == true)
        #expect(self.store.selectedRepositoryName == "delta")
        let calls = await self.fake.calls
        #expect(calls.contains("create delta") == true)
        #expect(calls.contains("describe delta") == true)
    }

    @Test func selectionFollowsRename() async {
        await self.connect(selecting: "beta")
        _ = await self.store.renameRepository("beta", to: "zeta")?.value
        await self.store.settle()
        #expect(self.store.selectedRepositoryName == "zeta")
    }

    @Test func invalidRenameNeverReachesServer() async {
        await self.connect(selecting: "beta")
        #expect(self.store.renameRepository("beta", to: "bad name") == nil)
        #expect(self.store.alerts.map(\.title) == ["Couldn't rename “beta”"])
        #expect(await self.fake.calls.contains { $0.hasPrefix("rename") } == false)
    }

    @Test func deleteSelectsRowThatTookItsPlace() async {
        await self.connect(selecting: "beta")
        _ = await self.store.deleteRepository("beta")?.value
        await self.store.settle()
        #expect(self.store.selectedRepositoryName == "gamma")
    }

    @Test func deletingLastRowSelectsNewLastRow() async {
        await self.connect(selecting: "mirror")
        _ = await self.store.deleteRepository("mirror")?.value
        await self.store.settle()
        #expect(self.store.selectedRepositoryName == "gamma")
    }

    @Test func changesRunOneAtATime() async {
        await self.connect(selecting: "alpha")
        await self.fake.hold("create delta")
        let first = self.store.createRepository(named: "delta", description: "")
        #expect(first != nil)
        #expect(self.store.isChanging == true)
        #expect(self.store.canChange == false)
        #expect(self.store.renameRepository("alpha", to: "omega") == nil)
        // Reads continue while a change runs.
        self.store.selectRepository(named: "gamma")
        await self.fake.waitForCall("refs gamma")
        await self.fake.release("create delta")
        await self.store.settle()
        #expect(self.store.isChanging == false)
        #expect(await self.fake.calls.contains("rename alpha omega") == false)
    }

    @Test func failedChangeShowsAlertAndRefreshes() async {
        await self.connect(selecting: "alpha")
        await self.fake.fail("sync", with: .server(code: .syncFailed, message: "fatal: repository not found"))
        let listsBefore = await self.fake.calls.filter { $0 == "list" }.count
        let succeeded = await self.store.syncRepository("mirror")?.value
        await self.store.settle()
        #expect(succeeded == false)
        #expect(self.store.alerts.first?.title == "Couldn't sync “mirror”")
        #expect(self.store.alerts.first?.message == "fatal: repository not found")
        #expect(await self.fake.calls.filter { $0 == "list" }.count == listsBefore + 1)
        #expect(self.store.isChanging == false)
    }

    @Test func cancellingMirrorStillRefreshes() async {
        await self.connect(selecting: "alpha")
        await self.fake.hold("mirror swift")
        let task = self.store.mirrorRepository(from: "https://github.com/apple/swift", named: "swift", description: "")
        await self.fake.waitForCall("mirror swift")
        let listsBefore = await self.fake.calls.filter { $0 == "list" }.count
        self.store.cancelChange()
        await self.fake.release("mirror swift")
        let succeeded = await task?.value
        await self.store.settle()
        #expect(succeeded == false)
        #expect(self.store.alerts.isEmpty == true)
        #expect(await self.fake.calls.filter { $0 == "list" }.count == listsBefore + 1)
    }

    @Test func mirrorSelectionLoadsMirrorStatus() async {
        await self.connect(selecting: "mirror")
        #expect(self.store.mirrorStatus?.upstream == FakeGitShellClient.upstream)
        self.store.selectRepository(named: "alpha")
        #expect(self.store.mirrorStatus == nil)
    }

    @Test func setDefaultBranchIsOnlyOfferedForOtherBranchesOfNormalRepositories() async {
        await self.connect(selecting: "alpha")
        #expect(self.store.canSetSelectedRefAsDefault == false)
        self.store.selectRef(named: "refs/heads/develop")
        #expect(self.store.canSetSelectedRefAsDefault == true)
        self.store.selectRef(named: "refs/tags/v1")
        #expect(self.store.canSetSelectedRefAsDefault == false)
    }

    // MARK: - GitHub description

    @Test func gitHubDescriptionIsEmptyWhenGitHubFails() async {
        let fake = self.fake
        let store = RepositoryStore(
            defaults: self.defaults,
            gitHub: GitHubClient { _ in
                throw URLError(.notConnectedToInternet)
            },
            makeClient: { _ in
                return fake
            }
        )
        #expect(await store.gitHubDescription(forURL: "https://github.com/o/r") == "")
    }

    // MARK: - Activation refresh

    @Test func becomingActiveRefreshesOnlyWhenListIsStale() async throws {
        var current = Date(timeIntervalSince1970: 1_000)
        let fake = self.fake
        let store = RepositoryStore(
            defaults: self.defaults,
            now: {
                return current
            },
            makeClient: { _ in
                return fake
            }
        )
        store.connect()
        await store.settle()
        let listCount = await fake.calls.filter { $0 == "list" }.count
        current = current.addingTimeInterval(30)
        store.applicationDidBecomeActive()
        await store.settle()
        #expect(await fake.calls.filter { $0 == "list" }.count == listCount)
        current = current.addingTimeInterval(61)
        store.applicationDidBecomeActive()
        await store.settle()
        #expect(await fake.calls.filter { $0 == "list" }.count == listCount + 1)
    }
}
