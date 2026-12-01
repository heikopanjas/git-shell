import AppKit
import GitShellKit

/// Mirror from GitHub (FR-18). The name follows the URL until the user edits it; the description is filled in
/// from GitHub once the URL stops changing, unless the user has typed one.
/// While `mirror` runs the fields are disabled and Cancel ends the ssh process.
@MainActor
final class MirrorSheet: NSViewController, NSTextFieldDelegate {
    private let store: RepositoryStore
    private let urlField = NSTextField()
    private let nameField = NSTextField()
    private let descriptionField = NSTextField()
    private let urlProblemLabel = NSTextField(labelWithString: "")
    private let nameProblemLabel = NSTextField(labelWithString: "")
    private let progressBar = NSProgressIndicator()
    private let progressRow = NSStackView()
    private let mirrorButton = NSButton(title: "Mirror", target: nil, action: nil)
    private var nameEditedByUser = false
    private var descriptionEditedByUser = false
    private var describedURL: String?
    private var descriptionTask: Task<Void, Never>?
    private var mirrorTask: Task<Bool, Never>?

    /// Waits for typing to pause, so GitHub's unauthenticated rate limit isn't spent on every keystroke.
    private static let descriptionDelay = Duration.milliseconds(500)

    init(store: RepositoryStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
        self.title = "Mirror from GitHub"
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override func loadView() -> Void {
        self.urlField.placeholderString = "https://github.com/owner/repo"
        self.urlField.delegate = self
        self.nameField.delegate = self
        self.descriptionField.delegate = self
        self.descriptionField.placeholderString = "Optional"
        for label in [self.urlProblemLabel, self.nameProblemLabel] {
            label.textColor = .systemRed
            label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            label.isHidden = true
        }

        self.progressBar.style = .bar
        self.progressBar.isIndeterminate = true
        let progressLabel = NSTextField(labelWithString: "Cloning from GitHub…")
        progressLabel.textColor = .secondaryLabelColor
        self.progressRow.orientation = .vertical
        self.progressRow.alignment = .leading
        self.progressRow.spacing = 6
        self.progressRow.addArrangedSubview(self.progressBar)
        self.progressRow.addArrangedSubview(progressLabel)
        self.progressBar.widthAnchor.constraint(equalTo: self.progressRow.widthAnchor).isActive = true
        self.progressRow.isHidden = true

        self.mirrorButton.target = self
        self.mirrorButton.action = #selector(self.mirror(_:))
        self.mirrorButton.keyEquivalent = "\r"
        self.mirrorButton.isEnabled = false
        let cancelButton = NSButton(title: "Cancel", target: self, action: #selector(self.cancel(_:)))
        cancelButton.keyEquivalent = "\u{1b}"

        let grid = NSGridView(views: [
            [SheetLayout.label("GitHub URL:"), self.urlField],
            [NSGridCell.emptyContentView, self.urlProblemLabel],
            [SheetLayout.label("Name:"), self.nameField],
            [NSGridCell.emptyContentView, self.nameProblemLabel],
            [SheetLayout.label("Description:"), self.descriptionField]
        ])
        self.view = SheetLayout.container(
            title: "Mirror from GitHub", grid: grid, buttons: [cancelButton, self.mirrorButton], width: 480, accessory: self.progressRow)
    }

    // MARK: - Validation

    func controlTextDidChange(_ notification: Notification) -> Void {
        let editedField = notification.object as? NSTextField
        if editedField === self.nameField {
            self.nameEditedByUser = true
        }
        if editedField === self.descriptionField {
            // Clearing the field hands it back to GitHub.
            self.descriptionEditedByUser = (self.descriptionField.stringValue.isEmpty == false)
        }
        let url = self.urlField.stringValue
        let suggestion = Validation.suggestedName(forGitHubURL: url)
        self.loadDescription(for: Validation.normalizedGitHubURL(url))
        if let suggestion, self.nameEditedByUser == false {
            self.nameField.stringValue = suggestion
        }
        self.urlProblemLabel.stringValue = "Enter a public GitHub repository URL, like https://github.com/owner/repo"
        let urlTrimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        self.urlProblemLabel.isHidden = (suggestion != nil || urlTrimmed.isEmpty == true)

        let nameProblem = Validation.repositoryNameProblem(self.nameField.stringValue)
        if let nameProblem, nameProblem != .empty {
            self.nameProblemLabel.stringValue = nameProblem.message
            self.nameProblemLabel.isHidden = false
        }
        else {
            self.nameProblemLabel.isHidden = true
        }
        self.mirrorButton.isEnabled = (suggestion != nil && nameProblem == nil)
    }

    /// Replaces a description that came from GitHub when the URL names a different repository.
    private func loadDescription(for url: String?) -> Void {
        if url == self.describedURL {
            return
        }
        self.describedURL = url
        self.descriptionTask?.cancel()
        if self.descriptionEditedByUser == true {
            return
        }
        self.descriptionField.stringValue = ""
        if let url {
            self.descriptionTask = Task { [weak self, store = self.store] in
                do {
                    try await Task.sleep(for: Self.descriptionDelay)
                }
                catch {
                    return
                }
                let description = await store.gitHubDescription(forURL: url)
                if Task.isCancelled == true {
                    return
                }
                if self?.descriptionEditedByUser == false {
                    self?.descriptionField.stringValue = description
                }
            }
        }
    }

    // MARK: - Actions

    @objc private func mirror(_ sender: Any?) -> Void {
        guard let url = Validation.normalizedGitHubURL(self.urlField.stringValue) else {
            return
        }
        let name = self.nameField.stringValue
        let description = self.descriptionField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let task = self.store.mirrorRepository(from: url, named: name, description: description) else {
            NSSound.beep()
            return
        }
        self.descriptionTask?.cancel()
        self.mirrorTask = task
        self.setRunning(true)
        Task { [weak self] in
            _ = await task.value
            self?.dismiss(nil)
        }
    }

    @objc private func cancel(_ sender: Any?) -> Void {
        if self.mirrorTask != nil {
            // The sheet closes when the cancelled task finishes; the server removes its temporary clone.
            self.store.cancelChange()
            return
        }
        self.dismiss(nil)
    }

    private func setRunning(_ running: Bool) -> Void {
        for field in [self.urlField, self.nameField, self.descriptionField] {
            field.isEnabled = (running == false)
        }
        self.mirrorButton.isEnabled = (running == false)
        self.progressRow.isHidden = (running == false)
        if running == true {
            self.progressBar.startAnimation(nil)
        }
        else {
            self.progressBar.stopAnimation(nil)
        }
    }
}
