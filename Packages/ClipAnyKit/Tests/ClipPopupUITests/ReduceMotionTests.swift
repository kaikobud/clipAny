import Foundation
import Testing
@testable import ClipPopupUI

/// Reduce Motion (NFR-14). The preview's slide-out is the popup's only animation; its
/// placement in real windows is `PreviewPanelTests.testReduceMotionPlacesWithoutSliding`.
@MainActor
struct ReduceMotionTests {
    @Test func testPreviewAnimationDisabled() {
        #expect(PreviewPanelController.slideDuration(reduceMotion: true) == 0)
        #expect(PreviewPanelController.slideDuration(reduceMotion: false) > 0)
    }
}
