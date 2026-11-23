import Observation

extension PopupViewModel {
    /// Which row is selected after the rows change.
    enum SelectionPolicy {
        /// The first row (open, typing, clearing the query).
        case first
        /// The same item if it is still listed, else the row at the same index (EC-30).
        case keep
        /// The row at this index, clamped (after a delete).
        case index(Int)
    }

    /// F-27: a new pin placement in Settings regroups the rows at once, also while
    /// the popup is open; the selection stays on the same item.
    func observePinPlacement(generation: Int) {
        _ = withObservationTracking {
            settings.pinPlacement
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, settingsGeneration == generation else { return }
                observePinPlacement(generation: generation)
                rebuild(selecting: .keep)
            }
        }
    }
}
