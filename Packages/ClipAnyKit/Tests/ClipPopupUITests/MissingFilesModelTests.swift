import ClipShared
import ClipTestSupport
import Foundation
import os
import Testing
@testable import ClipPopupUI

/// The checks behind the "missing" badges (EC-03): file rows on screen, once per opening.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct MissingFilesModelTests {
    /// Which files are "gone", and every path the checks asked about.
    private final class Disk: Sendable {
        private let state = OSAllocatedUnfairLock(initialState: (gone: Set<String>(), asked: [String]()))

        func remove(_ name: String) {
            state.withLock { _ = $0.gone.insert(name) }
        }

        func restore(_ name: String) {
            state.withLock { _ = $0.gone.remove(name) }
        }

        var asked: [String] {
            state.withLock { $0.asked }
        }

        func isMissing(_ url: URL) -> Bool {
            state.withLock {
                $0.asked.append(url.lastPathComponent)
                return $0.gone.contains(url.lastPathComponent)
            }
        }
    }

    private static func summary(_ id: Int64, kind: ItemKind = .file) -> ClipSummary {
        let date = Date(timeIntervalSince1970: 1_800_000_000 - Double(id))
        return ClipSummary(
            id: ItemID(id), kind: kind, title: "item \(id)", isPinned: false, firstCopiedAt: date, lastCopiedAt: date, byteSize: 10
        )
    }

    private static func content(_ id: Int64, _ names: [String]) -> ClipContent {
        ClipContent(id: ItemID(id), kind: .file, representations: names.enumerated().map { index, name in
            Representation(
                pasteboardItemIndex: index,
                type: PasteboardType.fileURL,
                data: URL(fileURLWithPath: "/tmp/\(name)").dataRepresentation
            )
        })
    }

    private func make(_ contents: [ClipContent]) async -> (MissingFilesModel, Disk) {
        let history = FakeHistory(contents.map { Self.summary($0.id.rawValue) })
        for content in contents {
            await history.setContent(content)
        }
        let disk = Disk()
        return (MissingFilesModel(reader: history, files: FileAvailability(timeout: .seconds(30)) { disk.isMissing($0) }), disk)
    }

    @Test func testChecksVisibleFileRowsOncePerOpening() async {
        let (model, disk) = await make([Self.content(1, ["a", "b"]), Self.content(2, ["c"])])
        disk.remove("b")

        // Closed: nothing is checked, though the row is there.
        model.rowDidAppear(Self.summary(1))
        await model.waitForChecks()
        #expect(disk.asked.isEmpty)

        model.popupDidOpen()
        model.rowDidAppear(Self.summary(1))
        model.rowDidAppear(Self.summary(3, kind: .text))
        await model.waitForChecks()
        #expect(model.states == [ItemID(1): MissingFiles(missing: 1, total: 2)])
        #expect(disk.asked == ["a", "b"], "once, and only the visible row's files")

        // The next opening looks again: the file is back, and the other row is visible too.
        model.popupDidClose()
        disk.restore("b")
        model.popupDidOpen()
        model.rowDidAppear(Self.summary(2))
        await model.waitForChecks()
        #expect(model.states == [ItemID(1): MissingFiles(missing: 0, total: 2), ItemID(2): MissingFiles(missing: 0, total: 1)])
    }

    @Test func testForgetsItemsNoLongerInTheHistory() async {
        let (model, disk) = await make([Self.content(1, ["a"])])
        disk.remove("a")
        model.popupDidOpen()
        model.rowDidAppear(Self.summary(1))
        await model.waitForChecks()
        #expect(model.state(of: Self.summary(1)) == MissingFiles(missing: 1, total: 1))

        model.prune(keeping: [])

        #expect(model.states.isEmpty)
    }

    /// The notice goes away with the next command, query change or close.
    @Test func testNoticeLastsUntilTheNextAction() async {
        let harness = await Harness(items("a", "b"))
        var spoken: [PopupNotice] = []
        harness.viewModel.onNotice = { spoken.append($0) }

        harness.viewModel.show(.filesMissing)
        #expect(harness.viewModel.notice == .filesMissing)
        #expect(spoken == [.filesMissing])
        await harness.send(.moveDown)
        #expect(harness.viewModel.notice == nil)

        harness.viewModel.show(.filesMissing)
        await harness.type("a")
        #expect(harness.viewModel.notice == nil)

        harness.viewModel.show(.filesMissing)
        harness.viewModel.didClose()
        #expect(harness.viewModel.notice == nil)
    }

    /// A notice that comes while the popup is closed waits for the next opening, also
    /// when that opening clears an old query; it isn't shown twice.
    @Test func testNoticeWaitsForTheNextOpening() async {
        let harness = await Harness(items("a", "b"))
        await harness.type("a")
        harness.viewModel.didClose()

        harness.viewModel.show(.diskFull)
        #expect(harness.viewModel.notice == nil)
        harness.viewModel.willOpen()
        #expect(harness.viewModel.notice == .diskFull)

        harness.viewModel.didClose()
        harness.viewModel.willOpen()
        #expect(harness.viewModel.notice == nil)
    }

    /// A later copy was saved before the popup opened: ⌘V no longer pastes the lost one,
    /// so the notice says what happened instead.
    @Test func testWaitingDiskFullNoticeChangesOnceACopyIsSaved() async {
        let harness = await Harness(items("a"))
        harness.viewModel.didClose()
        harness.viewModel.show(.diskFull)
        harness.viewModel.copyWasSaved()
        harness.viewModel.willOpen()
        #expect(harness.viewModel.notice == .diskWasFull)
    }
}
