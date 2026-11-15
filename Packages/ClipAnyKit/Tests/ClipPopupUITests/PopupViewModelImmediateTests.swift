import ClipShared
import Testing
@testable import ClipPopupUI

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PopupViewModelImmediateTests {
    /// Commands that need no awaiting run inside the key event (F-33: activation is
    /// granted while macOS still sees the key press); the rest are left to `handle`.
    @Test func testImmediateCommandsRunSynchronously() async {
        let harness = await Harness(items("alpha", "beta"))

        #expect(harness.viewModel.handleImmediately(.openSettings))
        #expect(harness.actions.settingsCount == 1)
        #expect(harness.viewModel.handleImmediately(.moveDown))
        #expect(harness.selectedTitle == "beta")
        #expect(harness.viewModel.handleImmediately(.escape))
        #expect(harness.actions.closeCount == 1)

        #expect(!harness.viewModel.handleImmediately(.select(.primary)))
        #expect(!harness.viewModel.handleImmediately(.deleteSelected))
        #expect(harness.actions.selections.isEmpty)
    }
}
