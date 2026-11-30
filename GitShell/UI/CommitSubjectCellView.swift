import AppKit

/// The history's Subject column: a merge symbol before merge commits.
@MainActor
final class CommitSubjectCellView: NSTableCellView {
    private let mergeImage = NSImageView()

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        self.mergeImage.image = NSImage(systemSymbolName: "arrow.triangle.merge", accessibilityDescription: "Merge commit")
        self.mergeImage.contentTintColor = .secondaryLabelColor
        self.mergeImage.setContentHuggingPriority(.required, for: .horizontal)
        let textField = NSTextField(labelWithString: "")
        textField.lineBreakMode = .byTruncatingTail
        textField.maximumNumberOfLines = 1
        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [self.mergeImage, textField])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: self.trailingAnchor, constant: -2),
            stack.centerYAnchor.constraint(equalTo: self.centerYAnchor)
        ])
        self.textField = textField
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func configure(subject: String, isMerge: Bool) -> Void {
        self.textField?.stringValue = subject
        self.mergeImage.isHidden = (isMerge == false)
        self.toolTip = subject
    }
}
