import AppKit

/// The repositories table; Return starts renaming the selected row (FR-12).
@MainActor
final class RepositoriesTableView: FontAdjustableTableView {
    private static let returnKeyCodes: Set<UInt16> = [36, 76]

    var onReturn: (() -> Void)?

    override func keyDown(with event: NSEvent) -> Void {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.numericPad, .function])
        if Self.returnKeyCodes.contains(event.keyCode) == true {
            if modifiers.isEmpty == true {
                if let onReturn = self.onReturn {
                    onReturn()
                    return
                }
            }
        }
        super.keyDown(with: event)
    }
}
