import Foundation
import Testing

/// F-01 AC2 baseline: `LSUIElement` keeps the app out of the Dock and the app switcher.
struct InfoPlistTests {
    @Test func testLSUIElementIsTrue() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "LSUIElement") as? Bool == true)
    }
}
