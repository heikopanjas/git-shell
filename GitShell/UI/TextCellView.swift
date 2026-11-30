import AppKit

/// A table cell with one single-line text field, editable on demand.
@MainActor
final class TextCellView: NSTableCellView {
    init(identifier: NSUserInterfaceItemIdentifier, alignment: NSTextAlignment = .natural, font: NSFont? = nil) {
        super.init(frame: .zero)
        self.identifier = identifier
        let textField = NSTextField(labelWithString: "")
        textField.lineBreakMode = .byTruncatingTail
        textField.maximumNumberOfLines = 1
        textField.alignment = alignment
        textField.drawsBackground = false
        textField.isBordered = false
        textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if let font {
            textField.font = font
        }
        textField.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(textField)
        NSLayoutConstraint.activate([
            textField.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 2),
            textField.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -2),
            textField.centerYAnchor.constraint(equalTo: self.centerYAnchor)
        ])
        self.textField = textField
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func setText(_ text: String, color: NSColor = .labelColor, toolTip: String? = nil) -> Void {
        self.textField?.stringValue = text
        self.textField?.textColor = color
        self.toolTip = toolTip
    }
}
