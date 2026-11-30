import AppKit

/// The shared layout of the sheets and the settings window: a bold title, a label/field grid and a button row.
@MainActor
enum SheetLayout {
    static func label(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.alignment = .right
        return label
    }

    static func container(title: String?, grid: NSGridView, buttons: [NSButton], width: CGFloat, accessory: NSView? = nil) -> NSView {
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.translatesAutoresizingMaskIntoConstraints = false

        let buttonRow = NSStackView(views: buttons)
        buttonRow.orientation = .horizontal
        buttonRow.spacing = 12

        var views: [NSView] = []
        if let title {
            let titleLabel = NSTextField(labelWithString: title)
            titleLabel.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
            views.append(titleLabel)
        }
        views.append(grid)
        if let accessory {
            views.append(accessory)
        }
        views.append(buttonRow)

        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.detachesHiddenViews = true
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let container = NSView()
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            container.widthAnchor.constraint(equalToConstant: width),
            grid.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40),
            buttonRow.trailingAnchor.constraint(equalTo: stack.trailingAnchor, constant: -20)
        ])
        if let accessory {
            accessory.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        }
        return container
    }
}
