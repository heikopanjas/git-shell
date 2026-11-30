import AppKit

/// The repositories table's diffable data source. Header clicks reach the data source, not the delegate,
/// so this subclass forwards sort changes (FR-4).
@MainActor
final class RepositoriesDataSource: NSTableViewDiffableDataSource<Int, String> {
    var onSortDescriptorsChange: ((NSSortDescriptor?) -> Void)?

    @objc func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) -> Void {
        self.onSortDescriptorsChange?(tableView.sortDescriptors.first)
    }
}
