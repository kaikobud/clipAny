import ClipShared

// MARK: - Footer and menu commands

public extension PopupViewModel {
    /// The footer's and menus' commands (F-33, F-53).
    func openSettings() {
        actions?.openSettings()
    }

    func showAbout() {
        actions?.showAbout()
    }

    func quit() {
        actions?.quit()
    }

    /// A footer control (F-43, F-33, F-53): the same paths as the keyboard shortcuts.
    func perform(_ action: PopupFooterAction) async {
        switch action {
        case .clear: await handle(.clear(.unpinned))
        case .clearAll: await handle(.clear(.all))
        case .openSettings: openSettings()
        case .showAbout: showAbout()
        case .quit: quit()
        }
    }
}
