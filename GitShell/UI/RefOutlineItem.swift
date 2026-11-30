import AppKit
import GitShellKit

/// An outline row: a group ("Branches", "Tags") or one ref. A class, because NSOutlineView tracks items by identity.
final class RefOutlineItem: NSObject {
    let title: String
    let ref: Ref?
    private(set) var children: [RefOutlineItem] = []

    var isGroup: Bool {
        return self.ref == nil
    }

    init(groupTitle: String) {
        self.title = groupTitle
        self.ref = nil
        super.init()
    }

    init(ref: Ref) {
        self.title = ref.name
        self.ref = ref
        super.init()
    }

    func setChildren(_ children: [RefOutlineItem]) -> Void {
        self.children = children
    }
}
