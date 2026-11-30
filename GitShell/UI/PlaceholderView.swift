import AppKit

/// Centred text with an optional spinner and buttons, covering the area it is placed over.
/// Used for every empty, loading and error state (spec section 4).
@MainActor
final class PlaceholderView: NSView {
    struct Action {
        let title: String
        let handler: @MainActor () -> Void
    }

    /// Spinners appear only after this delay, so fast commands never flash one.
    static let revealDelay = Duration.milliseconds(300)

    var backgroundColor = NSColor.windowBackgroundColor {
        didSet {
            self.needsDisplay = true
        }
    }

    private let stack = NSStackView()
    private let spinner = NSProgressIndicator()
    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let messageLabel = NSTextField(wrappingLabelWithString: "")
    private let hintLabel = NSTextField(wrappingLabelWithString: "")
    private let buttonRow = NSStackView()
    private var actions: [Action] = []
    private var currentKey: String?
    private var revealTask: Task<Void, Never>?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.setUp()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    override var wantsUpdateLayer: Bool {
        return true
    }

    override func updateLayer() -> Void {
        self.effectiveAppearance.performAsCurrentDrawingAppearance {
            self.layer?.backgroundColor = self.backgroundColor.cgColor
        }
    }

    /// Shows a state. `key` identifies it, so re-rendering the same state neither restarts the delay nor rebuilds buttons.
    func show(
        key: String, spinner: Bool = false, title: String = "", message: String = "", hint: String = "", actions: [Action] = [],
        delayed: Bool = false
    ) -> Void {
        if self.currentKey == key {
            return
        }
        self.currentKey = key
        self.revealTask?.cancel()
        self.titleLabel.stringValue = title
        self.titleLabel.isHidden = title.isEmpty
        self.messageLabel.stringValue = message
        self.messageLabel.isHidden = message.isEmpty
        self.hintLabel.stringValue = hint
        self.hintLabel.isHidden = hint.isEmpty
        self.spinner.isHidden = (spinner == false)
        if spinner == true {
            self.spinner.startAnimation(nil)
        }
        else {
            self.spinner.stopAnimation(nil)
        }
        self.setActions(actions)
        if delayed == true {
            self.isHidden = true
            self.revealTask = Task { [weak self] in
                try? await Task.sleep(for: Self.revealDelay)
                guard Task.isCancelled == false else {
                    return
                }
                self?.isHidden = false
            }
        }
        else {
            self.isHidden = false
        }
    }

    func hide() -> Void {
        self.revealTask?.cancel()
        self.currentKey = nil
        self.spinner.stopAnimation(nil)
        self.isHidden = true
    }

    // MARK: - Setup

    private func setUp() -> Void {
        self.wantsLayer = true
        self.isHidden = true

        self.spinner.style = .spinning
        self.spinner.controlSize = .regular
        self.spinner.isDisplayedWhenStopped = false

        self.titleLabel.font = NSFont.preferredFont(forTextStyle: .title3)
        self.messageLabel.textColor = .secondaryLabelColor
        self.hintLabel.textColor = .tertiaryLabelColor
        self.hintLabel.font = NSFont.preferredFont(forTextStyle: .callout)
        for label in [self.titleLabel, self.messageLabel, self.hintLabel] {
            label.alignment = .center
            label.isSelectable = true
            label.preferredMaxLayoutWidth = 440
        }

        self.buttonRow.orientation = .horizontal
        self.buttonRow.spacing = 12

        self.stack.orientation = .vertical
        self.stack.alignment = .centerX
        self.stack.spacing = 10
        self.stack.detachesHiddenViews = true
        for view in [self.spinner, self.titleLabel, self.messageLabel, self.buttonRow, self.hintLabel] {
            self.stack.addArrangedSubview(view)
        }
        self.stack.setCustomSpacing(16, after: self.messageLabel)
        self.stack.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(self.stack)
        NSLayoutConstraint.activate([
            self.stack.centerXAnchor.constraint(equalTo: self.centerXAnchor),
            self.stack.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            self.stack.leadingAnchor.constraint(greaterThanOrEqualTo: self.leadingAnchor, constant: 20),
            self.stack.topAnchor.constraint(greaterThanOrEqualTo: self.topAnchor, constant: 12)
        ])
    }

    private func setActions(_ actions: [Action]) -> Void {
        self.actions = actions
        for view in self.buttonRow.arrangedSubviews {
            view.removeFromSuperview()
        }
        for (index, action) in actions.enumerated() {
            let button = NSButton(title: action.title, target: self, action: #selector(self.buttonPressed(_:)))
            button.tag = index
            button.bezelStyle = .push
            self.buttonRow.addArrangedSubview(button)
        }
        self.buttonRow.isHidden = actions.isEmpty
    }

    @objc private func buttonPressed(_ sender: NSButton) -> Void {
        guard self.actions.indices.contains(sender.tag) == true else {
            return
        }
        self.actions[sender.tag].handler()
    }

    /// Pins the view over all of `container`.
    func pin(to container: NSView) -> Void {
        self.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(self)
        NSLayoutConstraint.activate([
            self.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            self.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            self.topAnchor.constraint(equalTo: container.topAnchor),
            self.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }
}
