import AppKit
import GitShellKit

/// The main window: toolbar, every menu and toolbar action, their validation, and alerts.
@MainActor
final class MainWindowController: NSWindowController, NSToolbarDelegate, NSSearchFieldDelegate, NSMenuItemValidation, NSToolbarItemValidation {
    private static let newRepositoryItem = NSToolbarItem.Identifier("newRepository")
    private static let mirrorItem = NSToolbarItem.Identifier("mirrorFromGitHub")
    private static let syncItem = NSToolbarItem.Identifier("syncNow")
    private static let refreshItem = NSToolbarItem.Identifier("refresh")
    private static let activityItem = NSToolbarItem.Identifier("activity")
    private static let searchItem = NSToolbarItem.Identifier("search")
    private static let defaultSize = NSSize(width: 1_200, height: 760)
    private static let minimumSize = NSSize(width: 900, height: 520)

    private let store: RepositoryStore
    private let mainViewController: MainViewController
    private let spinner = NSProgressIndicator()
    private var searchToolbarItem: NSSearchToolbarItem?
    private var presentedAlertID: UUID?
    private var observers: [ObservationLoop] = []

    init(store: RepositoryStore) {
        self.store = store
        self.mainViewController = MainViewController(store: store)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "GitShell"
        window.isRestorable = false
        window.contentViewController = self.mainViewController
        window.setContentSize(Self.defaultSize)
        window.contentMinSize = Self.minimumSize
        window.toolbarStyle = .unified
        window.autorecalculatesKeyViewLoop = true
        window.center()
        window.setFrameAutosaveName("MainWindow")
        super.init(window: window)

        let toolbar = NSToolbar(identifier: "MainToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar

        self.observers.append(
            ObservationLoop { [weak self] in
                self?.renderToolbarState()
            })
        self.observers.append(
            ObservationLoop { [weak self] in
                self?.presentNextAlert()
            })
    }

    required init?(coder: NSCoder) {
        return nil
    }

    private var repositoriesViewController: RepositoriesViewController {
        return self.mainViewController.repositoriesViewController
    }

    // MARK: - Rendering

    private func renderToolbarState() -> Void {
        if self.store.runningCommands > 0 {
            self.spinner.startAnimation(nil)
        }
        else {
            self.spinner.stopAnimation(nil)
        }
        // Read the state the validation depends on, so any change re-validates the toolbar.
        _ = self.store.isChanging
        _ = self.store.connection
        _ = self.store.selectedRepository
        _ = self.store.selectedRefName
        self.window?.toolbar?.validateVisibleItems()
    }

    /// FR-25: one sheet-style alert at a time; the next waits until it is dismissed.
    private func presentNextAlert() -> Void {
        guard let alert = self.store.alerts.first else {
            return
        }
        guard self.presentedAlertID == nil else {
            return
        }
        guard let window = self.window else {
            return
        }
        self.presentedAlertID = alert.id
        let panel = NSAlert()
        panel.alertStyle = .warning
        panel.messageText = alert.title
        panel.informativeText = alert.message
        panel.addButton(withTitle: "OK")
        panel.beginSheetModal(for: window) { [weak self] _ in
            self?.presentedAlertID = nil
            self?.store.dismissAlert(alert)
        }
    }

    // MARK: - Actions

    @objc func newRepository(_ sender: Any?) -> Void {
        let sheet = NewRepositorySheet { [weak self] name, description in
            self?.store.createRepository(named: name, description: description)
        }
        self.mainViewController.presentAsSheet(sheet)
    }

    @objc func mirrorFromGitHub(_ sender: Any?) -> Void {
        self.mainViewController.presentAsSheet(MirrorSheet(store: self.store))
    }

    @objc func syncNow(_ sender: Any?) -> Void {
        guard let repository = self.store.selectedRepository else {
            return
        }
        self.store.syncRepository(repository.name)
    }

    @objc func refresh(_ sender: Any?) -> Void {
        self.store.refresh()
    }

    @objc func focusSearch(_ sender: Any?) -> Void {
        self.searchToolbarItem?.beginSearchInteraction()
    }

    @objc func copyCloneURL(_ sender: Any?) -> Void {
        guard let name = self.store.selectedRepositoryName else {
            return
        }
        DisplayFormat.copyToPasteboard(self.store.cloneURL(for: name))
    }

    @objc func copyCommitHash(_ sender: Any?) -> Void {
        guard let hash = self.commitHashToCopy else {
            return
        }
        DisplayFormat.copyToPasteboard(hash)
    }

    @objc func renameRepository(_ sender: Any?) -> Void {
        self.repositoriesViewController.beginEditing(.name)
    }

    @objc func editDescription(_ sender: Any?) -> Void {
        self.repositoriesViewController.beginEditing(.description)
    }

    @objc func setDefaultBranch(_ sender: Any?) -> Void {
        guard let ref = self.store.selectedRef else {
            return
        }
        self.store.setDefaultBranch(ref)
    }

    @objc func openOnGitHub(_ sender: Any?) -> Void {
        guard let mirror = self.store.selectedRepository?.mirror else {
            return
        }
        NSWorkspace.shared.open(mirror.webURL)
    }

    @objc func detachFromUpstream(_ sender: Any?) -> Void {
        guard let repository = self.store.selectedRepository else {
            return
        }
        let name = repository.name
        self.confirm(
            title: "Stop mirroring “\(name)”?",
            message: "It becomes a normal repository you can push to. All branches and tags stay. This cannot be undone.",
            button: "Detach"
        ) { [weak self] in
            self?.store.detachRepository(name)
        }
    }

    @objc func moveToTrash(_ sender: Any?) -> Void {
        guard let repository = self.store.selectedRepository else {
            return
        }
        let name = repository.name
        self.confirm(
            title: "Move “\(name)” to the server trash?",
            message: "It is moved to /home/git/.trash on \(self.store.settings.host) and can be restored there by hand.",
            button: "Move to Trash"
        ) { [weak self] in
            self?.store.deleteRepository(name)
        }
    }

    /// A destructive confirmation sheet (spec section 4, Alerts).
    private func confirm(title: String, message: String, button: String, action: @escaping @MainActor () -> Void) -> Void {
        guard let window = self.window else {
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        let confirmButton = alert.addButton(withTitle: button)
        confirmButton.hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn {
                action()
            }
        }
    }

    /// The focused list decides: the outline's ref, otherwise the selected commit, otherwise the selected ref.
    private var commitHashToCopy: String? {
        let refsOutline = self.mainViewController.detailViewController.refsViewController.outlineView
        if self.window?.firstResponder === refsOutline {
            if let ref = self.store.selectedRef {
                return ref.commit
            }
        }
        if let commit = self.store.selectedCommit {
            return commit.hash
        }
        return self.store.selectedRef?.commit
    }

    // MARK: - Validation (spec section 4, Menus)

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        return self.isEnabled(menuItem.action)
    }

    func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
        return self.isEnabled(item.action)
    }

    private func isEnabled(_ action: Selector?) -> Bool {
        guard let action else {
            return false
        }
        let store = self.store
        let hasRepository = store.isConnected && store.selectedRepository != nil
        let hasMirror = hasRepository && store.selectedRepository?.isMirror == true
        switch action {
            case #selector(self.newRepository(_:)):
                return store.canChange
            case #selector(self.mirrorFromGitHub(_:)):
                return store.canChange
            case #selector(self.refresh(_:)):
                return store.isConnected
            case #selector(self.copyCloneURL(_:)):
                return hasRepository
            case #selector(self.copyCommitHash(_:)):
                return self.commitHashToCopy != nil
            case #selector(self.renameRepository(_:)):
                return hasRepository && store.canChange
            case #selector(self.editDescription(_:)):
                return hasRepository && store.canChange
            case #selector(self.setDefaultBranch(_:)):
                return store.canSetSelectedRefAsDefault
            case #selector(self.syncNow(_:)):
                return hasMirror && store.canChange
            case #selector(self.openOnGitHub(_:)):
                return hasMirror
            case #selector(self.detachFromUpstream(_:)):
                return hasMirror && store.canChange
            case #selector(self.moveToTrash(_:)):
                // ⌘⌫ deletes text while a cell is being edited.
                return hasRepository && store.canChange && (self.window?.firstResponder is NSText) == false
            default:
                return true
        }
    }

    // MARK: - NSToolbarDelegate

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        return [Self.newRepositoryItem, Self.mirrorItem, Self.syncItem, Self.refreshItem, .flexibleSpace, Self.activityItem, Self.searchItem]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        return self.toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        switch itemIdentifier {
            case Self.newRepositoryItem:
                return Self.buttonItem(itemIdentifier, label: "New Repository", symbol: "plus", action: #selector(self.newRepository(_:)))
            case Self.mirrorItem:
                return Self.buttonItem(
                    itemIdentifier, label: "Mirror from GitHub", symbol: "square.and.arrow.down", action: #selector(self.mirrorFromGitHub(_:)))
            case Self.syncItem:
                return Self.buttonItem(
                    itemIdentifier, label: "Sync Now", symbol: "arrow.triangle.2.circlepath", action: #selector(self.syncNow(_:)))
            case Self.refreshItem:
                return Self.buttonItem(itemIdentifier, label: "Refresh", symbol: "arrow.clockwise", action: #selector(self.refresh(_:)))
            case Self.activityItem:
                let item = NSToolbarItem(itemIdentifier: itemIdentifier)
                self.spinner.style = .spinning
                self.spinner.controlSize = .small
                self.spinner.isDisplayedWhenStopped = false
                item.view = self.spinner
                item.label = "Activity"
                return item
            case Self.searchItem:
                let item = NSSearchToolbarItem(itemIdentifier: itemIdentifier)
                item.searchField.placeholderString = "Filter"
                item.searchField.delegate = self
                item.label = "Filter"
                self.searchToolbarItem = item
                return item
            default:
                return nil
        }
    }

    private static func buttonItem(_ identifier: NSToolbarItem.Identifier, label: String, symbol: String, action: Selector) -> NSToolbarItem {
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = label
        item.paletteLabel = label
        item.toolTip = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
        item.action = action
        item.isBordered = true
        return item
    }

    // MARK: - NSSearchFieldDelegate (FR-6)

    func controlTextDidChange(_ notification: Notification) -> Void {
        guard let field = notification.object as? NSSearchField else {
            return
        }
        self.store.filterText = field.stringValue
    }
}
