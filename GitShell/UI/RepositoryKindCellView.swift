import AppKit

/// The Kind column: a mirror symbol, plus an orange warning when the last sync failed (FR-5).
@MainActor
final class RepositoryKindCellView: NSTableCellView {
    private let mirrorImage = NSImageView()
    private let warningImage = NSImageView()

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        self.mirrorImage.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: "Mirror")
        self.mirrorImage.contentTintColor = .secondaryLabelColor
        self.warningImage.image = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Last sync failed")
        self.warningImage.contentTintColor = .systemOrange
        let stack = NSStackView(views: [self.mirrorImage, self.warningImage])
        stack.orientation = .horizontal
        stack.spacing = 2
        stack.detachesHiddenViews = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 4),
            stack.centerYAnchor.constraint(equalTo: self.centerYAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func configure(isMirror: Bool, lastSyncFailed: Bool) -> Void {
        self.mirrorImage.isHidden = (isMirror == false)
        self.warningImage.isHidden = (lastSyncFailed == false)
        if lastSyncFailed == true {
            self.toolTip = "Mirror; the last sync failed"
        }
        else if isMirror == true {
            self.toolTip = "Mirror"
        }
        else {
            self.toolTip = nil
        }
    }
}
