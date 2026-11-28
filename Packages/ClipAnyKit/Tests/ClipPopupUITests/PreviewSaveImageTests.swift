import ClipHotkeys
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipPopupUI

/// Saving an image from the preview (F-68, T-100): which key presses ask the app to
/// save, and the file name it suggests.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PreviewSaveImageTests {
    private static let date = Date(timeIntervalSince1970: 1_800_000_000)

    private static func image(_ id: Int64, title: String, customTitle: String? = nil) -> ClipSummary {
        ClipSummary(
            id: ItemID(id), kind: .image, title: title, customTitle: customTitle, firstCopiedAt: date, lastCopiedAt: date,
            pixelSize: PixelSize(width: 4, height: 3), byteSize: 10
        )
    }

    /// Selects `id` and waits for the open preview to show it.
    private static func show(_ id: ItemID, in harness: Harness) async {
        harness.viewModel.select(id)
        await harness.waitUntil { harness.viewModel.preview.item == id }
        await harness.viewModel.preview.waitForContent()
    }

    /// F-68 AC1: ⌘S (`.saveImage`, or `.pin(S)` when a pin uses S) and the preview's
    /// "Save Image…" button save the image shown in the preview. With the preview closed
    /// or on a text item nothing is saved, and a pin on S is pasted as before (F-28).
    @Test func testCommandSSavesOnlyInImagePreview() async throws {
        let keyS = try #require(PinKey(rawValue: "S"))
        let harness = await Harness([
            Self.image(1, title: "Screenshot"),
            FakeHistory.text(2, "note"),
            FakeHistory.text(3, "signature", pinKey: keyS, pinOrder: 0),
        ])
        harness.viewModel.select(ItemID(1))

        await harness.send(.saveImage, .pin(keyS))
        #expect(harness.actions.savedImages.isEmpty, "preview closed")
        #expect(harness.actions.selections.map(\.id) == [ItemID(3)], "the pin on S is pasted")

        await harness.send(.togglePreview)
        await Self.show(ItemID(1), in: harness)
        #expect(harness.viewModel.preview.canSaveImage)
        await harness.send(.saveImage, .pin(keyS))
        await harness.viewModel.preview.saveImage()
        #expect(harness.actions.savedImages.map(\.id) == [ItemID(1), ItemID(1), ItemID(1)])
        #expect(harness.actions.savedImages.map(\.name) == ["Screenshot.png", "Screenshot.png", "Screenshot.png"])
        #expect(harness.actions.selections.map(\.id) == [ItemID(3)], "no pin pasted in an image preview")

        await Self.show(ItemID(2), in: harness)
        #expect(!harness.viewModel.preview.canSaveImage)
        await harness.send(.saveImage, .pin(keyS))
        await harness.viewModel.preview.saveImage()
        #expect(harness.actions.savedImages.count == 3, "nothing saved from a text preview")
        #expect(harness.actions.selections.map(\.id) == [ItemID(3), ItemID(3)])
    }

    private struct NameCase {
        var title: String
        var customTitle: String?
        var expected: String
    }

    /// The suggested name: the custom title, else the title, with the characters a file
    /// name can't hold (`/`, `:`, control characters) replaced by "-", surrounding
    /// spaces and leading dots dropped, at most 100 characters, else "Image"; plus ".png".
    @Test func testSuggestedFileName() async {
        let long = String(repeating: "a", count: 150)
        let cases: [NameCase] = [
            NameCase(title: "Quarterly Report", expected: "Quarterly Report.png"),
            NameCase(title: "x", customTitle: "Logo: final/v2", expected: "Logo- final-v2.png"),
            NameCase(title: "", expected: "Image.png"),
            NameCase(title: "  ..hidden  ", expected: "hidden.png"),
            NameCase(title: "...", expected: "Image.png"),
            NameCase(title: "tab\there", expected: "tab-here.png"),
            NameCase(title: long, expected: String(repeating: "a", count: 100) + ".png"),
        ]
        for testCase in cases {
            let harness = await Harness([Self.image(1, title: testCase.title, customTitle: testCase.customTitle)])
            await harness.send(.togglePreview)
            await Self.show(ItemID(1), in: harness)
            await harness.send(.saveImage)
            #expect(harness.actions.savedImages.map(\.name) == [testCase.expected], "\(testCase.title)")
        }
    }
}
