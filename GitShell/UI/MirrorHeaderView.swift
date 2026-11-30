import AppKit
import GitShellKit

/// The 44 pt strip above the lower panes for a selected mirror (FR-7):
/// upstream link · time since the last successful sync, and the last error on a second line.
@MainActor
final class MirrorHeaderView: NSView {
    static let height: CGFloat = 44

    var onOpenUpstream: (() -> Void)?

    private let linkButton = NSButton(title: "", target: nil, action: nil)
    private let syncedLabel = NSTextField(labelWithString: "")
    private let errorRow = NSStackView()
    private let errorLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.setUp()
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func update(upstream: URL, lastSuccessfulSync: Date?, lastAttemptFailed: Bool, message: String) -> Void {
        let title = "Mirror of " + DisplayFormat.upstreamName(upstream)
        self.linkButton.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .foregroundColor: NSColor.linkColor,
                .font: NSFont.systemFont(ofSize: NSFont.systemFontSize)
            ])
        self.linkButton.toolTip = MirrorInfo.webURL(for: upstream).absoluteString
        if let lastSuccessfulSync {
            self.syncedLabel.stringValue = "·  Last synced " + DisplayFormat.relative(lastSuccessfulSync)
            self.syncedLabel.toolTip = DisplayFormat.full(lastSuccessfulSync)
        }
        else {
            self.syncedLabel.stringValue = "·  Never synced successfully"
            self.syncedLabel.toolTip = nil
        }
        self.errorRow.isHidden = (lastAttemptFailed == false)
        var errorText = message
        if errorText.isEmpty == true {
            errorText = "The last sync failed."
        }
        self.errorLabel.stringValue = errorText
        self.errorLabel.toolTip = errorText
    }

    private func setUp() -> Void {
        self.linkButton.isBordered = false
        self.linkButton.target = self
        self.linkButton.action = #selector(self.openUpstream(_:))
        self.linkButton.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        self.syncedLabel.textColor = .secondaryLabelColor
        self.syncedLabel.lineBreakMode = .byTruncatingTail
        self.syncedLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let warning = NSImageView(
            image: NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Last sync failed") ?? NSImage())
        warning.contentTintColor = .systemOrange
        warning.setContentHuggingPriority(.required, for: .horizontal)
        self.errorLabel.textColor = .systemOrange
        self.errorLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        self.errorLabel.lineBreakMode = .byTruncatingMiddle
        self.errorLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        self.errorRow.orientation = .horizontal
        self.errorRow.spacing = 4
        self.errorRow.addArrangedSubview(warning)
        self.errorRow.addArrangedSubview(self.errorLabel)

        let firstRow = NSStackView(views: [self.linkButton, self.syncedLabel])
        firstRow.orientation = .horizontal
        firstRow.spacing = 6

        let rows = NSStackView(views: [firstRow, self.errorRow])
        rows.orientation = .vertical
        rows.alignment = .leading
        rows.spacing = 2
        rows.detachesHiddenViews = true
        rows.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(rows)

        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(separator)

        NSLayoutConstraint.activate([
            self.heightAnchor.constraint(equalToConstant: Self.height),
            rows.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 12),
            rows.trailingAnchor.constraint(lessThanOrEqualTo: self.trailingAnchor, constant: -12),
            rows.centerYAnchor.constraint(equalTo: self.centerYAnchor),
            self.errorLabel.widthAnchor.constraint(lessThanOrEqualTo: self.widthAnchor, constant: -48),
            separator.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: self.trailingAnchor),
            separator.bottomAnchor.constraint(equalTo: self.bottomAnchor)
        ])
    }

    @objc private func openUpstream(_ sender: Any?) -> Void {
        self.onOpenUpstream?()
    }
}
