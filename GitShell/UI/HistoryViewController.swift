import AppKit
import GitShellKit

/// The history table with paging (FR-9) and the empty-repository state (FR-10).
@MainActor
final class HistoryViewController: NSViewController, NSTableViewDelegate, NSMenuDelegate {
    private enum Column: String {
        case subject
        case author
        case date
        case commit
    }

    private static let section = 0
    /// FR-9: load more when the user scrolls within this many rows of the end.
    private static let loadMoreThreshold = 10

    let tableView = FontAdjustableTableView()
    private let store: RepositoryStore
    private let scrollView = NSScrollView()
    private let footer = NSTextField(labelWithString: "Showing the latest 1000 commits")
    private let placeholder = PlaceholderView()
    private var dataSource: NSTableViewDiffableDataSource<Int, String>?
    private var commitsByHash: [String: Commit] = [:]
    private var isApplyingState = false
    private var observers: [ObservationLoop] = []

    init(store: RepositoryStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func loadView() -> Void {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 840, height: 400))
        self.scrollView.documentView = self.tableView
        self.scrollView.hasVerticalScroller = true
        self.scrollView.autohidesScrollers = true
        self.scrollView.borderType = .noBorder

        self.footer.alignment = .center
        self.footer.textColor = .secondaryLabelColor
        self.footer.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)

        let stack = NSStackView(views: [self.scrollView, self.footer])
        stack.orientation = .vertical
        stack.spacing = 4
        stack.detachesHiddenViews = true
        stack.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            self.scrollView.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        self.placeholder.backgroundColor = .controlBackgroundColor
        self.placeholder.pin(to: view)
        self.view = view
    }

    override func viewDidLoad() -> Void {
        super.viewDidLoad()
        self.configureTable()
        self.scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(self.didScroll(_:)), name: NSView.boundsDidChangeNotification, object: self.scrollView.contentView)
        self.observers.append(
            ObservationLoop { [weak self] in
                self?.render()
            })
    }

    var selectedCommit: Commit? {
        let row = self.tableView.selectedRow
        guard row >= 0, let hash = self.dataSource?.itemIdentifier(forRow: row) else {
            return nil
        }
        return self.commitsByHash[hash]
    }

    // MARK: - Table setup

    private func configureTable() -> Void {
        let table = self.tableView
        table.style = .fullWidth
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = false
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.delegate = self

        let subject = Self.column(.subject, title: "Subject", width: 420)
        subject.resizingMask = [.autoresizingMask, .userResizingMask]
        table.addTableColumn(subject)
        table.addTableColumn(Self.column(.author, title: "Author", width: 160))
        table.addTableColumn(Self.column(.date, title: "Date", width: 120))
        table.addTableColumn(Self.column(.commit, title: "Commit", width: 80))
        table.autosaveName = "HistoryTable"
        table.autosaveTableColumns = true
        table.restoreFont(defaultsKey: "ui.historyFont")

        self.dataSource = NSTableViewDiffableDataSource<Int, String>(tableView: table) { [weak self] tableView, column, _, hash in
            guard let self else {
                return NSView()
            }
            return self.makeCell(tableView: tableView, column: column, hash: hash)
        }

        let menu = NSMenu()
        menu.delegate = self
        let copyHash = NSMenuItem(title: "Copy Commit Hash", action: #selector(self.copyClickedCommitHash(_:)), keyEquivalent: "")
        copyHash.target = self
        menu.addItem(copyHash)
        let copySubject = NSMenuItem(title: "Copy Subject", action: #selector(self.copyClickedSubject(_:)), keyEquivalent: "")
        copySubject.target = self
        menu.addItem(copySubject)
        table.menu = menu
    }

    private static func column(_ column: Column, title: String, width: CGFloat) -> NSTableColumn {
        let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column.rawValue))
        tableColumn.title = title
        tableColumn.width = width
        tableColumn.minWidth = 40
        tableColumn.resizingMask = .userResizingMask
        return tableColumn
    }

    private func makeCell(tableView: NSTableView, column: NSTableColumn, hash: String) -> NSView {
        guard let kind = Column(rawValue: column.identifier.rawValue) else {
            return NSView()
        }
        guard let commit = self.commitsByHash[hash] else {
            return NSView()
        }
        if kind == .subject {
            let cell =
                tableView.makeView(withIdentifier: column.identifier, owner: nil) as? CommitSubjectCellView
                ?? CommitSubjectCellView(identifier: column.identifier)
            cell.configure(subject: commit.subject, isMerge: commit.isMerge)
            cell.textField?.font = self.tableView.listFont
            return cell
        }
        let cell =
            tableView.makeView(withIdentifier: column.identifier, owner: nil) as? TextCellView
            ?? TextCellView(identifier: column.identifier)
        if kind == .commit {
            cell.textField?.font = self.tableView.monospacedListFont
        }
        else {
            cell.textField?.font = self.tableView.listFont
        }
        switch kind {
            case .subject:
                break
            case .author:
                cell.setText(commit.author)
            case .date:
                cell.setText(DisplayFormat.relative(commit.date), toolTip: DisplayFormat.full(commit.date))
            case .commit:
                cell.setText(DisplayFormat.shortHash(commit.hash), color: .secondaryLabelColor, toolTip: commit.hash)
        }
        return cell
    }

    // MARK: - Rendering

    private func render() -> Void {
        guard let dataSource = self.dataSource else {
            return
        }
        let commits = self.store.commits
        let changed = commits.filter { commit in
            guard let old = self.commitsByHash[commit.hash] else {
                return false
            }
            return old != commit
        }
        self.commitsByHash = Dictionary(commits.map { ($0.hash, $0) }) { first, _ in
            return first
        }
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([Self.section])
        // Hashes are unique in a linear log; the guard keeps a malformed duplicate from crashing the snapshot.
        var seen = Set<String>()
        snapshot.appendItems(commits.map(\.hash).filter { seen.insert($0).inserted }, toSection: Self.section)
        snapshot.reloadItems(changed.map(\.hash))

        self.isApplyingState = true
        dataSource.apply(snapshot, animatingDifferences: false)
        if let hash = self.store.selectedCommitHash, let row = dataSource.row(forItemIdentifier: hash) {
            if self.tableView.selectedRow != row {
                self.tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            }
        }
        else {
            self.tableView.deselectAll(nil)
        }
        self.isApplyingState = false

        self.footer.isHidden = (self.store.hasReachedCommitLimit == false)
        self.renderPlaceholder()
    }

    private func renderPlaceholder() -> Void {
        guard let repository = self.store.selectedRepository else {
            self.placeholder.hide()
            return
        }
        if self.store.refsState == .loaded {
            if self.store.refs.isEmpty == true {
                let cloneURL = self.store.cloneURL(for: repository.name)
                let copy = PlaceholderView.Action(title: "Copy Clone URL") {
                    DisplayFormat.copyToPasteboard(cloneURL)
                }
                self.placeholder.show(key: "empty:\(repository.name)", title: "Empty repository", message: "Push to \(cloneURL)", actions: [copy])
                return
            }
        }
        switch self.store.historyState {
            case .loading:
                self.placeholder.show(key: "loading", spinner: true, delayed: true)
            case .failed(let message):
                self.placeholder.show(key: "failed:\(message)", title: "Couldn't load the history", message: message)
            case .idle:
                self.placeholder.hide()
            case .loaded:
                self.placeholder.hide()
        }
    }

    // MARK: - Paging (FR-9)

    @objc private func didScroll(_ notification: Notification) -> Void {
        let count = self.tableView.numberOfRows
        guard count > 0 else {
            return
        }
        let visible = self.tableView.rows(in: self.tableView.visibleRect)
        let lastVisible = visible.location + visible.length - 1
        if lastVisible >= count - Self.loadMoreThreshold {
            self.store.loadMoreCommits()
        }
    }

    // MARK: - NSTableViewDelegate

    func tableViewSelectionDidChange(_ notification: Notification) -> Void {
        guard self.isApplyingState == false else {
            return
        }
        self.store.selectedCommitHash = self.selectedCommit?.hash
    }

    // MARK: - Context menu

    func menuNeedsUpdate(_ menu: NSMenu) -> Void {
        let row = self.tableView.clickedRow
        guard row >= 0 else {
            return
        }
        self.tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }

    @objc func copyClickedCommitHash(_ sender: Any?) -> Void {
        guard let commit = self.selectedCommit else {
            return
        }
        DisplayFormat.copyToPasteboard(commit.hash)
    }

    @objc func copyClickedSubject(_ sender: Any?) -> Void {
        guard let commit = self.selectedCommit else {
            return
        }
        DisplayFormat.copyToPasteboard(commit.subject)
    }
}

extension HistoryViewController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        return self.selectedCommit != nil
    }
}
