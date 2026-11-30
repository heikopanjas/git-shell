import Foundation
import GitShellKit

/// The column the repositories table is sorted by (FR-4). Ties fall back to the name.
struct RepositorySortOrder: Equatable {
    enum Key: String {
        case kind
        case name
        case description
        case defaultBranch
        case lastChange
        case size
    }

    static let byName = RepositorySortOrder(key: .name, ascending: true)

    let key: Key
    let ascending: Bool

    func sorted(_ repositories: [Repository]) -> [Repository] {
        return repositories.sorted { left, right in
            let order = self.compare(left, right)
            if order == .orderedSame {
                return left.name.localizedStandardCompare(right.name) == .orderedAscending
            }
            if self.ascending == true {
                return order == .orderedAscending
            }
            return order == .orderedDescending
        }
    }

    private func compare(_ left: Repository, _ right: Repository) -> ComparisonResult {
        switch self.key {
            case .kind:
                return Self.compare(left.isMirror, right.isMirror)
            case .name:
                return left.name.localizedStandardCompare(right.name)
            case .description:
                return left.description.localizedStandardCompare(right.description)
            case .defaultBranch:
                return (left.defaultBranch ?? "").localizedStandardCompare(right.defaultBranch ?? "")
            case .lastChange:
                return Self.compare(left.lastChange ?? .distantPast, right.lastChange ?? .distantPast)
            case .size:
                return Self.compare(left.sizeKiB, right.sizeKiB)
        }
    }

    private static func compare<T: Comparable>(_ left: T, _ right: T) -> ComparisonResult {
        if left < right {
            return .orderedAscending
        }
        if left > right {
            return .orderedDescending
        }
        return .orderedSame
    }

    private static func compare(_ left: Bool, _ right: Bool) -> ComparisonResult {
        if left == right {
            return .orderedSame
        }
        if left == false {
            return .orderedAscending
        }
        return .orderedDescending
    }
}
