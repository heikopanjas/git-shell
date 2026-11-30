import AppKit
import GitShellKit

/// A branch or tag row: short name, a "default" badge, the 7-character hash and the relative date.
@MainActor
final class RefCellView: NSTableCellView {
    private let badge = NSButton(title: "default", target: nil, action: nil)
    private let hashLabel = NSTextField(labelWithString: "")
    private let dateLabel = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier

        let nameLabel = NSTextField(labelWithString: "")
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)

        self.badge.bezelStyle = .badge
        self.badge.controlSize = .small
        self.badge.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        self.badge.refusesFirstResponder = true
        self.badge.setContentHuggingPriority(.required, for: .horizontal)
        self.badge.setContentCompressionResistancePriority(.required, for: .horizontal)

        self.hashLabel.font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        self.hashLabel.textColor = .secondaryLabelColor
        self.hashLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        self.dateLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        self.dateLabel.textColor = .secondaryLabelColor
        self.dateLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        let stack = NSStackView(views: [nameLabel, self.badge, self.hashLabel, self.dateLabel])
        stack.orientation = .horizontal
        stack.spacing = 6
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -4),
            stack.centerYAnchor.constraint(equalTo: self.centerYAnchor)
        ])
        self.textField = nameLabel
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func configure(ref: Ref, isDefault: Bool) -> Void {
        self.textField?.stringValue = ref.name
        if isDefault == true {
            self.textField?.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        }
        else {
            self.textField?.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        }
        self.badge.isHidden = (isDefault == false)
        self.hashLabel.stringValue = DisplayFormat.shortHash(ref.commit)
        self.dateLabel.stringValue = DisplayFormat.relative(ref.date)
        var toolTip = ref.fullName
        if ref.subject.isEmpty == false {
            toolTip += "\n" + ref.subject
        }
        if ref.date != nil {
            toolTip += "\n" + DisplayFormat.full(ref.date)
        }
        self.toolTip = toolTip
    }
}
