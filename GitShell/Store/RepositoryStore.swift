import Foundation
import GitShellKit
import Observation

/// All app state and orchestration (spec section 8). The only caller of `GitShellClient`.
/// Reads may overlap; changes run one at a time; a result that arrives after its selection changed is dropped.
@MainActor
@Observable
final class RepositoryStore {
    enum ConnectionState: Equatable {
        case connecting
        case connected
        case failed(GitShellError)
        case protocolMismatch(String)
    }

    /// Which repository to select after a `list` (FR-21).
    private enum SelectionRule {
        case keep
        case select(String)
        case afterDelete(index: Int)
    }

    static let pageSize = 50
    static let maximumCommitCount = GitShellCommand.maximumLogCount
    static let staleListInterval: TimeInterval = 60
    static let lastSelectionKey = "ui.lastSelectedRepository"

    // MARK: - State

    private(set) var connection = ConnectionState.connecting
    private(set) var settings: ServerSettings
    /// Unfiltered, in server order (by name).
    private(set) var repositories: [Repository] = []
    var filterText = ""
    var sortOrder = RepositorySortOrder.byName
    private(set) var selectedRepositoryName: String?
    private(set) var refs: [Ref] = []
    private(set) var refsState = LoadState.idle
    /// Full refname.
    private(set) var selectedRefName: String?
    private(set) var commits: [Commit] = []
    private(set) var historyState = LoadState.idle
    private(set) var commitLimit = RepositoryStore.pageSize
    private(set) var mirrorStatus: MirrorStatus?
    var selectedCommitHash: String?
    /// Drives the toolbar spinner.
    private(set) var runningCommands = 0
    private(set) var isChanging = false
    private(set) var lastListDate: Date?
    /// Failed actions waiting to be shown, oldest first.
    private(set) var alerts: [StoreAlert] = []

    // MARK: - Dependencies and tasks

    @ObservationIgnored private var client: any GitShellClientProtocol
    @ObservationIgnored private let makeClient: (ServerSettings) -> any GitShellClientProtocol
    @ObservationIgnored private let gitHub: GitHubClient
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var connectTask: Task<Void, Never>?
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var refsTask: Task<Void, Never>?
    @ObservationIgnored private var logTask: Task<Void, Never>?
    @ObservationIgnored private var mirrorStatusTask: Task<Void, Never>?
    @ObservationIgnored private var changeTask: Task<Bool, Never>?
    @ObservationIgnored private var isLoadingLog = false
    @ObservationIgnored private var pendingTaskCount = 0
    @ObservationIgnored private var idleWaiters: [CheckedContinuation<Void, Never>] = []

    init(
        defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init, gitHub: GitHubClient = GitHubClient(),
        makeClient: @escaping (ServerSettings) -> any GitShellClientProtocol
    ) {
        let settings = ServerSettings.load(from: defaults)
        self.defaults = defaults
        self.now = now
        self.gitHub = gitHub
        self.makeClient = makeClient
        self.settings = settings
        self.client = makeClient(settings)
    }

    // MARK: - Derived state

    /// Filtered by `filterText` (FR-6) and sorted by `sortOrder` (FR-4).
    var visibleRepositories: [Repository] {
        let filter = self.filterText.trimmingCharacters(in: .whitespacesAndNewlines)
        var repositories = self.repositories
        if filter.isEmpty == false {
            repositories = repositories.filter { repository in
                if repository.name.range(of: filter, options: .caseInsensitive) != nil {
                    return true
                }
                return repository.description.range(of: filter, options: .caseInsensitive) != nil
            }
        }
        return self.sortOrder.sorted(repositories)
    }

    var selectedRepository: Repository? {
        guard let name = self.selectedRepositoryName else {
            return nil
        }
        return self.repositories.first { $0.name == name }
    }

    var selectedRef: Ref? {
        guard let name = self.selectedRefName else {
            return nil
        }
        return self.refs.first { $0.fullName == name }
    }

    var selectedCommit: Commit? {
        guard let hash = self.selectedCommitHash else {
            return nil
        }
        return self.commits.first { $0.hash == hash }
    }

    var isConnected: Bool {
        return self.connection == .connected
    }

    /// Changes need a connection and run one at a time.
    var canChange: Bool {
        if self.isConnected == false {
            return false
        }
        return self.isChanging == false
    }

    /// FR-9: the history stops at 1000 commits and shows a footer.
    var hasReachedCommitLimit: Bool {
        if self.commitLimit < Self.maximumCommitCount {
            return false
        }
        return self.commits.count >= Self.maximumCommitCount
    }

    /// The full refname of the selected repository's default branch.
    var defaultBranchRefName: String? {
        guard let branch = self.selectedRepository?.defaultBranch else {
            return nil
        }
        return "refs/heads/" + branch
    }

    /// FR-15: a non-default branch of a normal repository.
    var canSetSelectedRefAsDefault: Bool {
        guard let repository = self.selectedRepository else {
            return false
        }
        guard let ref = self.selectedRef else {
            return false
        }
        if repository.isMirror == true {
            return false
        }
        if ref.kind != .branch {
            return false
        }
        if ref.fullName == self.defaultBranchRefName {
            return false
        }
        return self.canChange
    }

    func cloneURL(for name: String) -> String {
        return self.settings.cloneURL(for: name)
    }

    // MARK: - Connection

    /// FR-1 and FR-2: on launch, on Retry and after a settings change.
    func connect() -> Void {
        self.connectTask?.cancel()
        self.refreshTask?.cancel()
        self.connection = .connecting
        let client = self.client
        let restored = self.selectedRepositoryName ?? self.defaults.string(forKey: Self.lastSelectionKey)
        self.connectTask = self.spawn {
            do {
                let version = try await self.perform {
                    return try await client.protocolVersion()
                }
                guard version == GitShellClient.supportedProtocolVersion else {
                    self.connection = .protocolMismatch(version)
                    return
                }
                self.connection = .connected
                if let restored {
                    await self.reloadList(rule: .select(restored))
                }
                else {
                    await self.reloadList(rule: .keep)
                }
            }
            catch is CancellationError {
                return
            }
            catch {
                self.connection = .failed(Self.gitShellError(error))
            }
        }
    }

    /// Saves new settings and reconnects (spec section 9).
    func updateSettings(_ settings: ServerSettings) -> Void {
        guard settings != self.settings else {
            return
        }
        settings.save(to: self.defaults)
        self.settings = settings
        self.client = self.makeClient(settings)
        self.connect()
    }

    // MARK: - Refresh

    /// FR-21: `list`, keep the selection, reload its refs, history and mirror header.
    func refresh() -> Void {
        guard self.isConnected == true else {
            return
        }
        self.refreshTask?.cancel()
        self.refreshTask = self.spawn {
            await self.reloadList(rule: .keep)
        }
    }

    /// FR-23: refresh when the app becomes active and the last `list` is more than 60 seconds old.
    func applicationDidBecomeActive() -> Void {
        guard let lastListDate = self.lastListDate else {
            return
        }
        if self.now().timeIntervalSince(lastListDate) > Self.staleListInterval {
            self.refresh()
        }
    }

    private func reloadList(rule: SelectionRule) async -> Void {
        let client = self.client
        do {
            let repositories = try await self.perform {
                return try await client.list()
            }
            self.repositories = repositories.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            self.lastListDate = self.now()
            self.applySelection(rule)
        }
        catch {
            self.handleReadError(error) { message in
                self.presentAlert(title: "Couldn't load the repository list", message: message)
            }
        }
    }

    private func applySelection(_ rule: SelectionRule) -> Void {
        var target: String?
        switch rule {
            case .keep:
                target = self.existingName(self.selectedRepositoryName)
            case .select(let name):
                target = self.existingName(name) ?? self.existingName(self.selectedRepositoryName)
            case .afterDelete(let index):
                let visible = self.visibleRepositories
                if visible.isEmpty == false {
                    target = visible[min(index, visible.count - 1)].name
                }
        }
        if target != self.selectedRepositoryName {
            self.selectRepository(named: target)
        }
        else {
            self.loadDetails(preferredRef: self.selectedRefName)
        }
    }

    private func existingName(_ name: String?) -> String? {
        guard let name else {
            return nil
        }
        if self.repositories.contains(where: { $0.name == name }) == true {
            return name
        }
        return nil
    }

    // MARK: - Selection

    /// FR-8: clears the lower panes at once, then loads refs (and the mirror header for mirrors).
    func selectRepository(named name: String?) -> Void {
        guard name != self.selectedRepositoryName else {
            return
        }
        self.selectedRepositoryName = name
        if let name {
            self.defaults.set(name, forKey: Self.lastSelectionKey)
        }
        self.clearDetails()
        self.loadDetails(preferredRef: nil)
    }

    /// FR-9: selecting a branch or tag loads its first page of history.
    func selectRef(named fullName: String?) -> Void {
        guard fullName != self.selectedRefName else {
            return
        }
        self.selectedRefName = fullName
        self.commits = []
        self.commitLimit = Self.pageSize
        self.selectedCommitHash = nil
        self.loadLog()
    }

    /// FR-9: called when the history is scrolled to within 10 rows of its end.
    func loadMoreCommits() -> Void {
        guard self.isLoadingLog == false else {
            return
        }
        guard self.historyState == .loaded else {
            return
        }
        guard self.commits.count >= self.commitLimit else {
            // The last page was short: the history has no more commits.
            return
        }
        guard self.commitLimit < Self.maximumCommitCount else {
            return
        }
        self.commitLimit = min(self.commitLimit + Self.pageSize, Self.maximumCommitCount)
        self.loadLog()
    }

    private func clearDetails() -> Void {
        self.refsTask?.cancel()
        self.logTask?.cancel()
        self.mirrorStatusTask?.cancel()
        self.isLoadingLog = false
        self.refs = []
        self.refsState = .idle
        self.selectedRefName = nil
        self.commits = []
        self.historyState = .idle
        self.commitLimit = Self.pageSize
        self.mirrorStatus = nil
        self.selectedCommitHash = nil
    }

    private func loadDetails(preferredRef: String?) -> Void {
        guard let repository = self.selectedRepository else {
            return
        }
        self.loadRefs(for: repository.name, preferredRef: preferredRef)
        if repository.isMirror == true {
            self.loadMirrorStatus(for: repository.name)
        }
        else {
            self.mirrorStatusTask?.cancel()
            self.mirrorStatus = nil
        }
    }

    private func loadRefs(for name: String, preferredRef: String?) -> Void {
        self.refsTask?.cancel()
        if self.refs.isEmpty == true {
            self.refsState = .loading
        }
        let client = self.client
        self.refsTask = self.spawn {
            do {
                let refs = try await self.perform {
                    return try await client.refs(of: name)
                }
                guard Task.isCancelled == false else {
                    return
                }
                guard self.selectedRepositoryName == name else {
                    return
                }
                self.refs = refs
                self.refsState = .loaded
                self.selectInitialRef(preferred: preferredRef)
            }
            catch {
                guard self.selectedRepositoryName == name else {
                    return
                }
                self.handleReadError(error) { message in
                    self.refsState = .failed(message)
                }
            }
        }
    }

    /// Keeps the previous ref across a refresh, otherwise selects the default branch (FR-8).
    private func selectInitialRef(preferred: String?) -> Void {
        var target: String?
        if let preferred, self.refs.contains(where: { $0.fullName == preferred }) == true {
            target = preferred
        }
        else if let defaultRef = self.defaultBranchRefName, self.refs.contains(where: { $0.fullName == defaultRef }) == true {
            target = defaultRef
        }
        else {
            target = self.refs.first { $0.kind == .branch }?.fullName ?? self.refs.first?.fullName
        }
        if target == self.selectedRefName {
            self.loadLog()
        }
        else {
            self.selectRef(named: target)
        }
    }

    private func loadLog() -> Void {
        self.logTask?.cancel()
        guard let name = self.selectedRepositoryName else {
            self.historyState = .idle
            return
        }
        guard let refName = self.selectedRefName else {
            self.historyState = .idle
            return
        }
        let count = self.commitLimit
        if self.commits.isEmpty == true {
            self.historyState = .loading
        }
        self.isLoadingLog = true
        let client = self.client
        self.logTask = self.spawn {
            do {
                let commits = try await self.perform {
                    return try await client.log(of: name, revision: refName, count: count)
                }
                guard Task.isCancelled == false else {
                    return
                }
                guard self.isCurrentLog(name: name, refName: refName, count: count) == true else {
                    return
                }
                self.isLoadingLog = false
                self.commits = commits
                self.historyState = .loaded
                if self.selectedCommit == nil {
                    self.selectedCommitHash = nil
                }
            }
            catch {
                guard Task.isCancelled == false else {
                    return
                }
                guard self.isCurrentLog(name: name, refName: refName, count: count) == true else {
                    return
                }
                self.isLoadingLog = false
                self.handleReadError(error) { message in
                    self.historyState = .failed(message)
                }
            }
        }
    }

    private func isCurrentLog(name: String, refName: String, count: Int) -> Bool {
        if self.selectedRepositoryName != name {
            return false
        }
        if self.selectedRefName != refName {
            return false
        }
        return self.commitLimit == count
    }

    private func loadMirrorStatus(for name: String) -> Void {
        self.mirrorStatusTask?.cancel()
        let client = self.client
        self.mirrorStatusTask = self.spawn {
            do {
                let status = try await self.perform {
                    return try await client.mirrorStatus(of: name)
                }
                guard Task.isCancelled == false else {
                    return
                }
                guard self.selectedRepositoryName == name else {
                    return
                }
                self.mirrorStatus = status
            }
            catch {
                // The header falls back to the list's mirror fields; only a lost connection matters here.
                self.handleReadError(error) { _ in }
            }
        }
    }

    // MARK: - Changes

    /// FR-11
    @discardableResult
    func createRepository(named name: String, description: String) -> Task<Bool, Never>? {
        return self.performChange(failureTitle: "Couldn't create “\(name)”", success: .select(name)) { client in
            try await client.create(name)
            if description.isEmpty == false {
                try await client.describe(name, description: description)
            }
        }
    }

    /// FR-12. An invalid name never reaches the server.
    @discardableResult
    func renameRepository(_ name: String, to newName: String) -> Task<Bool, Never>? {
        guard newName != name else {
            return nil
        }
        if let problem = Validation.repositoryNameProblem(newName) {
            self.presentAlert(title: "Couldn't rename “\(name)”", message: problem.message + ".")
            return nil
        }
        return self.performChange(failureTitle: "Couldn't rename “\(name)”", success: .select(newName)) { client in
            try await client.rename(name, to: newName)
        }
    }

    /// FR-13
    @discardableResult
    func describeRepository(_ name: String, description: String) -> Task<Bool, Never>? {
        return self.performChange(failureTitle: "Couldn't change the description of “\(name)”", success: .keep) { client in
            try await client.describe(name, description: description)
        }
    }

    /// FR-14. The confirmation is the view's job.
    @discardableResult
    func deleteRepository(_ name: String) -> Task<Bool, Never>? {
        let index = self.visibleRepositories.firstIndex { $0.name == name } ?? 0
        return self.performChange(failureTitle: "Couldn't move “\(name)” to the trash", success: .afterDelete(index: index)) { client in
            try await client.delete(name)
        }
    }

    /// FR-15
    @discardableResult
    func setDefaultBranch(_ ref: Ref) -> Task<Bool, Never>? {
        guard let repository = self.selectedRepository else {
            return nil
        }
        let name = repository.name
        return self.performChange(failureTitle: "Couldn't set the default branch of “\(name)”", success: .keep) { client in
            try await client.setHead(of: name, branch: ref.name)
        }
    }

    /// FR-18. The one cancellable change; see `cancelChange()`.
    @discardableResult
    func mirrorRepository(from url: String, named name: String, description: String) -> Task<Bool, Never>? {
        return self.performChange(failureTitle: "Couldn't mirror “\(name)”", success: .select(name)) { client in
            try await client.mirror(name, from: url)
            if description.isEmpty == false {
                try await client.describe(name, description: description)
            }
        }
    }

    /// FR-19
    @discardableResult
    /// GitHub's description for the Mirror sheet (FR-18). Empty when the repository has none or GitHub can't be reached:
    /// the description is optional, so a failure needs no alert.
    func gitHubDescription(forURL url: String) async -> String {
        return (try? await self.gitHub.description(ofGitHubURL: url)) ?? ""
    }

    func syncRepository(_ name: String) -> Task<Bool, Never>? {
        return self.performChange(failureTitle: "Couldn't sync “\(name)”", success: .keep) { client in
            try await client.sync(name)
        }
    }

    /// FR-20. The confirmation is the view's job.
    @discardableResult
    func detachRepository(_ name: String) -> Task<Bool, Never>? {
        return self.performChange(failureTitle: "Couldn't detach “\(name)”", success: .keep) { client in
            try await client.detach(name)
        }
    }

    /// Cancels the running change; the transport ends ssh and the store refreshes.
    func cancelChange() -> Void {
        self.changeTask?.cancel()
    }

    /// Runs one change, then refreshes with the action's selection rule, also after a failure,
    /// because the server state may have changed partly. Returns `nil` when another change is running.
    private func performChange(
        failureTitle: String, success: SelectionRule, operation: @escaping (any GitShellClientProtocol) async throws -> Void
    ) -> Task<Bool, Never>? {
        guard self.canChange == true else {
            return nil
        }
        self.isChanging = true
        let client = self.client
        let task = self.spawn { () -> Bool in
            var succeeded = false
            var rule = SelectionRule.keep
            var shouldRefresh = true
            do {
                try await self.perform {
                    try await operation(client)
                }
                succeeded = true
                rule = success
            }
            catch is CancellationError {
                rule = .keep
            }
            catch {
                let gitShellError = Self.gitShellError(error)
                if case .connection = gitShellError {
                    self.connection = .failed(gitShellError)
                    shouldRefresh = false
                }
                else {
                    self.presentAlert(title: failureTitle, message: gitShellError.localizedDescription)
                }
            }
            if shouldRefresh == true {
                // A separate task, so the refresh still runs when this change was cancelled.
                let refresh = self.spawn {
                    await self.reloadList(rule: rule)
                }
                await refresh.value
            }
            self.isChanging = false
            return succeeded
        }
        self.changeTask = task
        return task
    }

    // MARK: - Alerts

    func presentAlert(title: String, message: String) -> Void {
        self.alerts.append(StoreAlert(title: title, message: message))
    }

    func dismissAlert(_ alert: StoreAlert) -> Void {
        self.alerts.removeAll { $0.id == alert.id }
    }

    // MARK: - Tests

    /// Waits until every task the store started has finished.
    func settle() async -> Void {
        if self.pendingTaskCount == 0 {
            return
        }
        await withCheckedContinuation { continuation in
            self.idleWaiters.append(continuation)
        }
    }

    // MARK: - Helpers

    /// Starts a main-actor task and counts it for `settle()`.
    @discardableResult
    private func spawn<T: Sendable>(_ operation: @escaping @MainActor () async -> T) -> Task<T, Never> {
        self.pendingTaskCount += 1
        return Task { @MainActor in
            let result = await operation()
            self.pendingTaskCount -= 1
            if self.pendingTaskCount == 0 {
                let waiters = self.idleWaiters
                self.idleWaiters = []
                for waiter in waiters {
                    waiter.resume()
                }
            }
            return result
        }
    }

    /// Counts a running command for the toolbar spinner.
    private func perform<T>(_ operation: () async throws -> T) async throws -> T {
        self.runningCommands += 1
        defer {
            self.runningCommands -= 1
        }
        return try await operation()
    }

    /// A lost connection switches the whole window to the connection-failed state; other errors go to `report`.
    private func handleReadError(_ error: any Error, report: (String) -> Void) -> Void {
        if error is CancellationError {
            return
        }
        let gitShellError = Self.gitShellError(error)
        if case .connection = gitShellError {
            self.connection = .failed(gitShellError)
            return
        }
        report(gitShellError.localizedDescription)
    }

    private static func gitShellError(_ error: any Error) -> GitShellError {
        if let gitShellError = error as? GitShellError {
            return gitShellError
        }
        return .unexpected(exitStatus: -1, stderr: error.localizedDescription)
    }
}
