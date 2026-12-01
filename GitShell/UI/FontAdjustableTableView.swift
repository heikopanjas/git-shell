import AppKit

/// A table whose text font the user picks with the font panel (⌘T) or View > Bigger, Smaller and Actual Size (FR-26).
/// Each table saves its font in UserDefaults, so it survives restarts. Cell providers read `listFont`.
@MainActor
class FontAdjustableTableView: NSTableView, NSFontChanging {
    private static let defaultFont = NSFont.systemFont(ofSize: NSFont.systemFontSize)
    private static let sizeRange: ClosedRange<CGFloat> = 9 ... 36
    /// Line height plus this padding keeps the standard 24 pt rows at the default 13 pt font.
    private static let rowPadding: CGFloat = 8

    private(set) var listFont = FontAdjustableTableView.defaultFont
    private var fontDefaultsKey: String?

    /// The monospaced system font at the list font's size, for commit hashes.
    var monospacedListFont: NSFont {
        return NSFont.monospacedSystemFont(ofSize: self.listFont.pointSize, weight: .regular)
    }

    /// Loads the font saved under `key` and saves later changes there.
    func restoreFont(defaultsKey key: String) -> Void {
        self.fontDefaultsKey = key
        if let data = UserDefaults.standard.data(forKey: key),
            let font = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSFont.self, from: data)
        {
            self.apply(font)
        }
        else {
            self.apply(Self.defaultFont)
        }
    }

    // MARK: - Font panel

    func changeFont(_ sender: NSFontManager?) -> Void {
        guard let sender else {
            return
        }
        self.setListFont(sender.convert(self.listFont))
    }

    func validModesForFontPanel(_ fontPanel: NSFontPanel) -> NSFontPanel.ModeMask {
        return [.collection, .face, .size]
    }

    /// Shows this table's font in the font panel while the table has focus.
    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted == true {
            NSFontManager.shared.setSelectedFont(self.listFont, isMultiple: false)
        }
        return accepted
    }

    // MARK: - View menu

    @objc func makeListFontBigger(_ sender: Any?) -> Void {
        self.setListFont(NSFontManager.shared.convert(self.listFont, toSize: self.listFont.pointSize + 1))
    }

    @objc func makeListFontSmaller(_ sender: Any?) -> Void {
        self.setListFont(NSFontManager.shared.convert(self.listFont, toSize: self.listFont.pointSize - 1))
    }

    @objc func resetListFont(_ sender: Any?) -> Void {
        self.setListFont(Self.defaultFont)
    }

    // MARK: - Helpers

    private func setListFont(_ font: NSFont) -> Void {
        let size = min(max(font.pointSize, Self.sizeRange.lowerBound), Self.sizeRange.upperBound)
        let clamped = NSFontManager.shared.convert(font, toSize: size)
        self.apply(clamped)
        NSFontManager.shared.setSelectedFont(clamped, isMultiple: false)
        self.save(clamped)
        self.reloadData()
    }

    private func apply(_ font: NSFont) -> Void {
        self.listFont = font
        self.rowHeight = ceil(NSLayoutManager().defaultLineHeight(for: font)) + Self.rowPadding
    }

    /// The default font is stored as no value, so a later change of the system font still applies.
    private func save(_ font: NSFont) -> Void {
        guard let key = self.fontDefaultsKey else {
            return
        }
        if font == Self.defaultFont {
            UserDefaults.standard.removeObject(forKey: key)
            return
        }
        if let data = try? NSKeyedArchiver.archivedData(withRootObject: font, requiringSecureCoding: true) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
