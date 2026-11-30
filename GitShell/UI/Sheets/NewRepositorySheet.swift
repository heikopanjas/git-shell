import AppKit
import GitShellKit

/// New Repository (FR-11): name and description, with the name checked as the user types.
@MainActor
final class NewRepositorySheet: NSViewController, NSTextFieldDelegate {
    private let onCreate: (String, String) -> Void
    private let nameField = NSTextField()
    private let descriptionField = NSTextField()
    private let problemLabel = NSTextField(labelWithString: "")
    private let createButton = NSButton(title: "Create", target: nil, action: nil)

    init(onCreate: @escaping (String, String) -> Void) {
        self.onCreate = onCreate
        super.init(nibName: nil, bundle: nil)
        self.title = "New Repository"
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func loadView() -> Void {
        self.nameField.placeholderString = "my-project"
        self.nameField.delegate = self
        self.descriptionField.placeholderString = "Optional"
        self.problemLabel.textColor = .systemRed
        self.problemLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        self.problemLabel.isHidden = true

        self.createButton.target = self
        self.createButton.action = #selector(self.create(_:))
        self.createButton.keyEquivalent = "\r"
        self.createButton.isEnabled = false
        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(self.cancel(_:)))
        cancelButton.keyEquivalent = "\u{1b}"

        let grid = NSGridView(views: [
            [SheetLayout.label("Name:"), self.nameField],
            [NSGridCell.emptyContentView, self.problemLabel],
            [SheetLayout.label("Description:"), self.descriptionField]
        ])
        self.view = SheetLayout.container(title: "New Repository", grid: grid, buttons: [cancelButton, self.createButton], width: 420)
    }

    func controlTextDidChange(_ notification: Notification) -> Void {
        let problem = Validation.repositoryNameProblem(self.nameField.stringValue)
        self.createButton.isEnabled = (problem == nil)
        if let problem, problem != .empty {
            self.problemLabel.stringValue = problem.message
            self.problemLabel.isHidden = false
        }
        else {
            self.problemLabel.isHidden = true
        }
    }

    @objc private func create(_ sender: Any?) -> Void {
        let name = self.nameField.stringValue
        guard Validation.isValidRepositoryName(name) == true else {
            return
        }
        let description = self.descriptionField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        self.dismiss(nil)
        self.onCreate(name, description)
    }

    @objc private func cancel(_ sender: Any?) -> Void {
        self.dismiss(nil)
    }
}
