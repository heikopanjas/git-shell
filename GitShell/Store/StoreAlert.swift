import Foundation

/// A failed action waiting to be shown as a sheet-style alert (FR-25).
struct StoreAlert: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let message: String
}
