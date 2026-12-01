import AppKit
import GitShellKit

/// Host, user, port and repository path (spec section 9). Apply saves and reconnects.
@MainActor
final class SettingsWindowController: NSWindowController, NSTextFieldDelegate {
    private let store: RepositoryStore
    private let hostField = NSTextField()
    private let userField = NSTextField()
    private let portField = NSTextField()
    private let pathField = NSTextField()
    private let problemLabel = NSTextField(wrappingLabelWithString: "")
    private let applyButton = NSButton(title: "Apply", target: nil, action: nil)

    init(store: RepositoryStore) {
        self.store = store
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 220), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Settings"
        window.isRestorable = false
        super.init(window: window)
        window.contentView = self.makeContent()
        window.center()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// Shows the window with the current settings.
    func showSettings() -> Void {
        let settings = self.store.settings
        self.hostField.stringValue = settings.host
        self.userField.stringValue = settings.user
        self.portField.stringValue = String(settings.port)
        self.pathField.stringValue = settings.repositoryPath
        self.validate()
        self.showWindow(nil)
        self.window?.makeKeyAndOrderFront(nil)
        self.window?.makeFirstResponder(self.hostField)
    }

    private func makeContent() -> NSView {
        for field in [self.hostField, self.userField, self.portField, self.pathField] {
            field.delegate = self
        }
        self.portField.alignment = .right
        self.pathField.placeholderString = "repos"
        self.problemLabel.textColor = .systemRed
        self.problemLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        self.problemLabel.isHidden = true
        self.applyButton.target = self
        self.applyButton.action = #selector(self.apply(_:))
        self.applyButton.keyEquivalent = "\r"

        let pathNote = NSTextField(labelWithString: "Used only for clone URLs.")
        pathNote.textColor = .secondaryLabelColor
        pathNote.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        let grid = NSGridView(views: [
            [SheetLayout.label("Host:"), self.hostField],
            [SheetLayout.label("User:"), self.userField],
            [SheetLayout.label("Port:"), self.portField],
            [SheetLayout.label("Repository path:"), self.pathField],
            [NSGridCell.emptyContentView, pathNote]
        ])
        self.portField.widthAnchor.constraint(equalToConstant: 80).isActive = true
        grid.cell(for: self.portField)?.xPlacement = .leading
        return SheetLayout.container(title: nil, grid: grid, buttons: [self.applyButton], width: 420, accessory: self.problemLabel)
    }

    // MARK: - Validation

    func controlTextDidChange(_ notification: Notification) -> Void {
        self.validate()
    }

    private var enteredSettings: ServerSettings {
        return ServerSettings(
            host: self.hostField.stringValue.trimmingCharacters(in: .whitespaces),
            user: self.userField.stringValue.trimmingCharacters(in: .whitespaces),
            port: Int(self.portField.stringValue.trimmingCharacters(in: .whitespaces)) ?? 0,
            repositoryPath: self.pathField.stringValue.trimmingCharacters(in: .whitespaces)
        )
    }

    /// Apply is enabled only when every field is valid and something changed.
    private func validate() -> Void {
        let settings = self.enteredSettings
        let problems = [
            ServerSettings.hostProblem(settings.host),
            ServerSettings.userProblem(settings.user),
            ServerSettings.portProblem(settings.port),
            ServerSettings.repositoryPathProblem(settings.repositoryPath)
        ].compactMap { $0 }
        self.problemLabel.stringValue = problems.joined(separator: "\n")
        self.problemLabel.isHidden = problems.isEmpty
        self.applyButton.isEnabled = (problems.isEmpty == true && settings != self.store.settings)
    }

    @objc private func apply(_ sender: Any?) -> Void {
        let settings = self.enteredSettings
        guard settings.isValid == true else {
            return
        }
        self.store.updateSettings(settings)
        self.validate()
        self.window?.close()
    }
}
