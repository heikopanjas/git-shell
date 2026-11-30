import AppKit
import GitShellKit

/// Branches & tags as a source-list outline (FR-8, FR-15).
@MainActor
final class RefsViewController: NSViewController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    private static let groupCellIdentifier = NSUserInterfaceItemIdentifier("group")
    private static let refCellIdentifier = NSUserInterfaceItemIdentifier("ref")

    let outlineView = NSOutlineView()
    private let store: RepositoryStore
    private let placeholder = PlaceholderView()
    private let branchesGroup = RefOutlineItem(groupTitle: "Branches")
    private let tagsGroup = RefOutlineItem(groupTitle: "Tags")
    private var itemsByName: [String: RefOutlineItem] = [:]
    private var displayedRefs: [Ref] = []
    private var displayedDefault: String?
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
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 400))
        let scrollView = NSScrollView()
        scrollView.documentView = self.outlineView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        self.placeholder.backgroundColor = .clear
        self.placeholder.pin(to: view)
        self.view = view
    }

    override func viewDidLoad() -> Void {
        super.viewDidLoad()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ref"))
        column.resizingMask = .autoresizingMask
        self.outlineView.addTableColumn(column)
        self.outlineView.outlineTableColumn = column
        self.outlineView.headerView = nil
        self.outlineView.style = .sourceList
        self.outlineView.floatsGroupRows = false
        self.outlineView.allowsEmptySelection = true
        self.outlineView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        self.outlineView.dataSource = self
        self.outlineView.delegate = self

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(NSMenuItem(title: "Set as Default Branch", action: #selector(MainWindowController.setDefaultBranch(_:)), keyEquivalent: ""))
        let copy = NSMenuItem(title: "Copy Commit Hash", action: #selector(self.copyClickedCommitHash(_:)), keyEquivalent: "")
        copy.target = self
        menu.addItem(copy)
        self.outlineView.menu = menu

        self.observers.append(
            ObservationLoop { [weak self] in
                self?.render()
            })
    }

    var selectedRef: Ref? {
        let row = self.outlineView.selectedRow
        guard row >= 0 else {
            return nil
        }
        return (self.outlineView.item(atRow: row) as? RefOutlineItem)?.ref
    }

    // MARK: - Rendering

    private func render() -> Void {
        let refs = self.store.refs
        let defaultRef = self.store.defaultBranchRefName
        let selectedName = self.store.selectedRefName
        self.isApplyingState = true
        if refs != self.displayedRefs || defaultRef != self.displayedDefault {
            self.rebuild(refs: refs)
            self.displayedDefault = defaultRef
        }
        self.select(fullName: selectedName)
        self.isApplyingState = false
        self.renderPlaceholder()
    }

    private func rebuild(refs: [Ref]) -> Void {
        self.displayedRefs = refs
        let items = refs.map(RefOutlineItem.init(ref:))
        self.itemsByName = Dictionary(
            uniqueKeysWithValues: items.compactMap { item in
                guard let ref = item.ref else {
                    return nil
                }
                return (ref.fullName, item)
            })
        self.branchesGroup.setChildren(items.filter { $0.ref?.kind == .branch })
        self.tagsGroup.setChildren(items.filter { $0.ref?.kind == .tag })
        self.outlineView.reloadData()
        self.outlineView.expandItem(nil, expandChildren: true)
    }

    private func select(fullName: String?) -> Void {
        guard let fullName, let item = self.itemsByName[fullName] else {
            self.outlineView.deselectAll(nil)
            return
        }
        let row = self.outlineView.row(forItem: item)
        guard row >= 0 else {
            return
        }
        if self.outlineView.selectedRow != row {
            self.outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        self.outlineView.scrollRowToVisible(row)
    }

    private func renderPlaceholder() -> Void {
        switch self.store.refsState {
            case .loading:
                self.placeholder.show(key: "loading", spinner: true, delayed: true)
            case .failed(let message):
                self.placeholder.show(key: "failed:\(message)", title: "Couldn't load branches and tags", message: message)
            case .idle:
                self.placeholder.hide()
            case .loaded:
                self.placeholder.hide()
        }
    }

    // MARK: - NSOutlineViewDataSource

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let item = item as? RefOutlineItem else {
            return self.rootItems.count
        }
        return item.children.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let item = item as? RefOutlineItem else {
            return self.rootItems[index]
        }
        return item.children[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        return (item as? RefOutlineItem)?.isGroup ?? false
    }

    /// Both groups appear once the refs are loaded; an empty repository shows neither.
    private var rootItems: [RefOutlineItem] {
        if self.displayedRefs.isEmpty == true {
            return []
        }
        return [self.branchesGroup, self.tagsGroup]
    }

    // MARK: - NSOutlineViewDelegate

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
        return (item as? RefOutlineItem)?.isGroup ?? false
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        return (item as? RefOutlineItem)?.isGroup == false
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let item = item as? RefOutlineItem else {
            return nil
        }
        guard let ref = item.ref else {
            let cell =
                outlineView.makeView(withIdentifier: Self.groupCellIdentifier, owner: nil) as? TextCellView
                ?? TextCellView(identifier: Self.groupCellIdentifier)
            cell.setText(item.title, color: .secondaryLabelColor)
            return cell
        }
        let cell =
            outlineView.makeView(withIdentifier: Self.refCellIdentifier, owner: nil) as? RefCellView
            ?? RefCellView(identifier: Self.refCellIdentifier)
        cell.configure(ref: ref, isDefault: ref.fullName == self.displayedDefault)
        return cell
    }

    func outlineViewSelectionDidChange(_ notification: Notification) -> Void {
        guard self.isApplyingState == false else {
            return
        }
        self.store.selectRef(named: self.selectedRef?.fullName)
    }

    // MARK: - Context menu

    func menuNeedsUpdate(_ menu: NSMenu) -> Void {
        let row = self.outlineView.clickedRow
        guard row >= 0 else {
            return
        }
        guard let ref = (self.outlineView.item(atRow: row) as? RefOutlineItem)?.ref else {
            return
        }
        self.store.selectRef(named: ref.fullName)
    }

    @objc func copyClickedCommitHash(_ sender: Any?) -> Void {
        guard let ref = self.store.selectedRef else {
            return
        }
        DisplayFormat.copyToPasteboard(ref.commit)
    }
}

extension RefsViewController: NSMenuItemValidation {
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(self.copyClickedCommitHash(_:)) {
            return self.store.selectedRef != nil
        }
        return true
    }
}
