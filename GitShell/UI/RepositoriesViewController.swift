import AppKit
import GitShellKit

/// The repositories table across the full width (FR-4 to FR-6, FR-12, FR-13).
@MainActor
final class RepositoriesViewController: NSViewController, NSTableViewDelegate, NSTextFieldDelegate, NSMenuDelegate {
    /// The two inline-editable columns.
    enum EditableColumn {
        case name
        case description

        var key: RepositorySortOrder.Key {
            switch self {
                case .name:
                    return .name
                case .description:
                    return .description
            }
        }
    }

    private struct Edit {
        let repositoryName: String
        let column: EditableColumn
        let originalText: String
        weak var textField: NSTextField?
    }

    private static let section = 0

    let tableView = RepositoriesTableView()
    private let store: RepositoryStore
    private let scrollView = NSScrollView()
    private let emptyView = PlaceholderView()
    private var dataSource: RepositoriesDataSource?
    private var displayed: [String: Repository] = [:]
    private var isApplyingState = false
    private var edit: Edit?
    private var editWasCancelled = false
    private var observers: [ObservationLoop] = []

    init(store: RepositoryStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func loadView() -> Void {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 1_200, height: 340))
        self.scrollView.documentView = self.tableView
        self.scrollView.hasVerticalScroller = true
        self.scrollView.hasHorizontalScroller = false
        self.scrollView.autohidesScrollers = true
        self.scrollView.borderType = .noBorder
        self.scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(self.scrollView)
        NSLayoutConstraint.activate([
            self.scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            self.scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            self.scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            self.scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        self.emptyView.backgroundColor = .controlBackgroundColor
        self.emptyView.pin(to: view)
        self.view = view
    }

    override func viewDidLoad() -> Void {
        super.viewDidLoad()
        self.configureTable()
        self.observers.append(
            ObservationLoop { [weak self] in
                self?.render()
            })
    }

    // MARK: - Table setup

    private func configureTable() -> Void {
        let table = self.tableView
        table.style = .fullWidth
        table.usesAlternatingRowBackgroundColors = true
        table.allowsMultipleSelection = false
        table.allowsEmptySelection = true
        table.allowsColumnReordering = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.delegate = self
        table.onReturn = { [weak self] in
            self?.beginEditing(.name)
        }

        table.addTableColumn(Self.column(.kind, title: "Kind", width: 44, fixed: true))
        table.addTableColumn(Self.column(.name, title: "Name", width: 180))
        let description = Self.column(.description, title: "Description", width: 360)
        description.resizingMask = [.autoresizingMask, .userResizingMask]
        table.addTableColumn(description)
        table.addTableColumn(Self.column(.defaultBranch, title: "Default Branch", width: 120))
        table.addTableColumn(Self.column(.lastChange, title: "Last Change", width: 120))
        let size = Self.column(.size, title: "Size", width: 80)
        size.headerCell.alignment = .right
        table.addTableColumn(size)
        table.autosaveName = "RepositoriesTable"
        table.autosaveTableColumns = true
        table.restoreFont(defaultsKey: "ui.repositoriesFont")

        let dataSource = RepositoriesDataSource(tableView: table) { [weak self] tableView, column, _, name in
            guard let self else {
                return NSView()
            }
            return self.makeCell(tableView: tableView, column: column, name: name)
        }
        dataSource.onSortDescriptorsChange = { [weak self] descriptor in
            self?.applySortDescriptor(descriptor)
        }
        self.dataSource = dataSource

        if let restored = table.sortDescriptors.first {
            self.applySortDescriptor(restored)
        }
        else {
            table.sortDescriptors = [NSSortDescriptor(key: RepositorySortOrder.Key.name.rawValue, ascending: true)]
        }

        let menu = NSMenu()
        menu.delegate = self
        for item in MainMenu.repositoryItems(includingCopyCloneURL: true) {
            menu.addItem(item)
        }
        table.menu = menu
    }

    private static func column(_ key: RepositorySortOrder.Key, title: String, width: CGFloat, fixed: Bool = false) -> NSTableColumn {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(key.rawValue))
        column.title = title
        column.width = width
        column.minWidth = 40
        column.resizingMask = .userResizingMask
        column.sortDescriptorPrototype = NSSortDescriptor(key: key.rawValue, ascending: true)
        if fixed == true {
            column.minWidth = width
            column.maxWidth = width
            column.resizingMask = []
        }
        return column
    }

    private func applySortDescriptor(_ descriptor: NSSortDescriptor?) -> Void {
        guard let descriptor else {
            self.store.sortOrder = .byName
            return
        }
        guard let rawKey = descriptor.key else {
            return
        }
        guard let key = RepositorySortOrder.Key(rawValue: rawKey) else {
            return
        }
        self.store.sortOrder = RepositorySortOrder(key: key, ascending: descriptor.ascending)
    }

    // MARK: - Cells

    private func makeCell(tableView: NSTableView, column: NSTableColumn, name: String) -> NSView {
        guard let key = RepositorySortOrder.Key(rawValue: column.identifier.rawValue) else {
            return NSView()
        }
        guard let repository = self.displayed[name] else {
            return NSView()
        }
        if key == .kind {
            let cell =
                tableView.makeView(withIdentifier: column.identifier, owner: nil) as? RepositoryKindCellView
                ?? RepositoryKindCellView(identifier: column.identifier)
            cell.configure(isMirror: repository.isMirror, lastSyncFailed: repository.mirror?.lastAttemptFailed ?? false)
            return cell
        }
        let cell =
            tableView.makeView(withIdentifier: column.identifier, owner: nil) as? TextCellView
            ?? self.makeTextCell(key: key, identifier: column.identifier)
        cell.textField?.font = self.tableView.listFont
        switch key {
            case .kind:
                break
            case .name:
                cell.setText(repository.name)
            case .description:
                if repository.description.isEmpty == true {
                    cell.setText("No description", color: .secondaryLabelColor)
                }
                else {
                    cell.setText(repository.description, toolTip: repository.description)
                }
            case .defaultBranch:
                cell.setText(repository.defaultBranch ?? "—")
            case .lastChange:
                cell.setText(DisplayFormat.relative(repository.lastChange), toolTip: DisplayFormat.full(repository.lastChange))
            case .size:
                cell.setText(DisplayFormat.size(kiB: repository.sizeKiB))
        }
        return cell
    }

    private func makeTextCell(key: RepositorySortOrder.Key, identifier: NSUserInterfaceItemIdentifier) -> TextCellView {
        if key == .size {
            return TextCellView(identifier: identifier, alignment: .right)
        }
        return TextCellView(identifier: identifier)
    }

    // MARK: - Rendering

    private func render() -> Void {
        guard let dataSource = self.dataSource else {
            return
        }
        let visible = self.store.visibleRepositories
        let selectedName = self.store.selectedRepositoryName

        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([Self.section])
        snapshot.appendItems(visible.map(\.name), toSection: Self.section)
        let changed = visible.filter { repository in
            guard let old = self.displayed[repository.name] else {
                return false
            }
            return old != repository
        }
        snapshot.reloadItems(changed.map(\.name))
        self.displayed = Dictionary(uniqueKeysWithValues: visible.map { ($0.name, $0) })

        self.isApplyingState = true
        dataSource.apply(snapshot, animatingDifferences: false)
        self.selectRow(named: selectedName)
        self.isApplyingState = false

        self.renderEmptyState()
    }

    private func selectRow(named name: String?) -> Void {
        guard let name, let row = self.dataSource?.row(forItemIdentifier: name) else {
            self.tableView.deselectAll(nil)
            return
        }
        if self.tableView.selectedRow != row {
            self.tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        self.tableView.scrollRowToVisible(row)
    }

    private func renderEmptyState() -> Void {
        if self.store.isConnected == false {
            self.emptyView.hide()
            return
        }
        if self.store.lastListDate == nil {
            self.emptyView.show(key: "loading", spinner: true, delayed: true)
            return
        }
        if self.store.repositories.isEmpty == true {
            let action = PlaceholderView.Action(title: "New Repository") {
                NSApp.sendAction(#selector(MainWindowController.newRepository(_:)), to: nil, from: nil)
            }
            self.emptyView.show(key: "empty", title: "No repositories yet", actions: [action])
            return
        }
        self.emptyView.hide()
    }

    // MARK: - NSTableViewDelegate

    func tableViewSelectionDidChange(_ notification: Notification) -> Void {
        guard self.isApplyingState == false else {
            return
        }
        let row = self.tableView.selectedRow
        guard row >= 0 else {
            self.store.selectRepository(named: nil)
            return
        }
        self.store.selectRepository(named: self.dataSource?.itemIdentifier(forRow: row))
    }

    // MARK: - Inline editing (FR-12, FR-13)

    func beginEditing(_ column: EditableColumn) -> Void {
        guard self.store.canChange == true else {
            NSSound.beep()
            return
        }
        guard let name = self.store.selectedRepositoryName, let repository = self.store.selectedRepository else {
            return
        }
        guard let row = self.dataSource?.row(forItemIdentifier: name) else {
            return
        }
        let columnIndex = self.tableView.column(withIdentifier: NSUserInterfaceItemIdentifier(column.key.rawValue))
        guard columnIndex >= 0 else {
            return
        }
        self.tableView.scrollRowToVisible(row)
        guard let cell = self.tableView.view(atColumn: columnIndex, row: row, makeIfNecessary: true) as? NSTableCellView,
            let textField = cell.textField
        else {
            return
        }
        var original = repository.name
        if column == .description {
            original = repository.description
        }
        self.edit = Edit(repositoryName: name, column: column, originalText: original, textField: textField)
        self.editWasCancelled = false
        textField.stringValue = original
        textField.textColor = .labelColor
        textField.isEditable = true
        textField.delegate = self
        self.view.window?.makeFirstResponder(textField)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            self.editWasCancelled = true
            self.view.window?.makeFirstResponder(self.tableView)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ notification: Notification) -> Void {
        guard let edit = self.edit else {
            return
        }
        self.edit = nil
        guard let textField = edit.textField else {
            return
        }
        textField.isEditable = false
        textField.delegate = nil
        let text = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if self.view.window?.firstResponder == nil {
            self.view.window?.makeFirstResponder(self.tableView)
        }
        if self.editWasCancelled == true {
            self.restoreRow(edit.repositoryName)
            return
        }
        if text == edit.originalText {
            self.restoreRow(edit.repositoryName)
            return
        }
        var task: Task<Bool, Never>?
        switch edit.column {
            case .name:
                task = self.store.renameRepository(edit.repositoryName, to: text)
            case .description:
                task = self.store.describeRepository(edit.repositoryName, description: text)
        }
        guard let task else {
            self.restoreRow(edit.repositoryName)
            return
        }
        Task { [weak self] in
            if await task.value == false {
                self?.restoreRow(edit.repositoryName)
            }
        }
        // Keep focus in the table, so Return renames again and arrow keys keep working.
        self.view.window?.makeFirstResponder(self.tableView)
    }

    /// Redraws a row from the store's data, undoing any text left in an edited cell.
    private func restoreRow(_ name: String) -> Void {
        guard let dataSource = self.dataSource else {
            return
        }
        var snapshot = dataSource.snapshot()
        guard snapshot.itemIdentifiers.contains(name) == true else {
            return
        }
        snapshot.reloadItems([name])
        self.isApplyingState = true
        dataSource.apply(snapshot, animatingDifferences: false)
        self.selectRow(named: self.store.selectedRepositoryName)
        self.isApplyingState = false
    }

    // MARK: - NSMenuDelegate

    /// A right-click selects the clicked row, so the context menu acts on it.
    func menuNeedsUpdate(_ menu: NSMenu) -> Void {
        let row = self.tableView.clickedRow
        guard row >= 0 else {
            return
        }
        self.store.selectRepository(named: self.dataSource?.itemIdentifier(forRow: row))
    }
}
