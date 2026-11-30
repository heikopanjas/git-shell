import Foundation
import Observation

/// Runs `render` now and again after every change to the observable state it reads.
/// `withObservationTracking` fires once per registration, so the loop registers again after each change.
@MainActor
final class ObservationLoop {
    private let render: @MainActor () -> Void
    private var isActive = true

    init(_ render: @escaping @MainActor () -> Void) {
        self.render = render
        self.track()
    }

    func cancel() -> Void {
        self.isActive = false
    }

    private func track() -> Void {
        guard self.isActive == true else {
            return
        }
        withObservationTracking {
            self.render()
        } onChange: { [weak self] in
            // onChange fires before the new value is stored; render on the next main-actor turn to see it.
            Task { @MainActor in
                self?.track()
            }
        }
    }
}
