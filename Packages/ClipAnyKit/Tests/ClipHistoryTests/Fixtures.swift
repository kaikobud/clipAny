import ClipShared
import Foundation
import GRDB
@testable import ClipHistory

/// Builders and probes shared by the ClipHistory tests.
enum Fixtures {
    static let epoch = Date(timeIntervalSince1970: 1_800_000_000)

    /// `epoch + seconds`.
    static func time(_ seconds: Double) -> Date {
        epoch.addingTimeInterval(seconds)
    }

    static let policy200 = RetentionPolicy(historyLimit: 200, sort: .lastCopied)

    /// A plain-text clip, optionally with extra representations of the same text.
    static func text(
        _ text: String,
        at seconds: Double = 0,
        source: AppIdentity? = nil,
        extraTypes: [String] = []
    ) -> NewClip {
        let representations = ([PasteboardType.plainText] + extraTypes).map {
            Representation(pasteboardItemIndex: 0, type: $0, data: Data(text.utf8))
        }
        return NewClip(
            kind: extraTypes.isEmpty ? .text : .richText,
            title: TitleSanitizer.title(from: text),
            searchText: text,
            contentHash: .text(text),
            representations: representations,
            source: source,
            capturedAt: time(seconds)
        )
    }

    /// A clip with one representation of `bytes` (e.g. a large image).
    static func data(_ bytes: Data, type: String = PasteboardType.png, title: String = "image", at seconds: Double = 0) -> NewClip {
        NewClip(
            kind: .image,
            title: title,
            searchText: "",
            contentHash: .image(bytes),
            representations: [Representation(pasteboardItemIndex: 0, type: type, data: bytes)],
            capturedAt: time(seconds)
        )
    }

    /// Records `count` distinct texts `prefix0…`, one second apart starting at `start`.
    @discardableResult
    static func recordTexts(
        _ store: HistoryStore,
        count: Int,
        prefix: String = "item",
        start: Double = 0,
        policy: RetentionPolicy = policy200
    ) async throws -> [ItemID] {
        var ids: [ItemID] = []
        for index in 0 ..< count {
            let outcome = try await store.record(text("\(prefix)\(index)", at: start + Double(index)), policy: policy)
            ids.append(outcome.id)
        }
        return ids
    }

    /// Pins items directly in the database (independent of the pin API under test).
    static func pin(_ store: HistoryStore, _ ids: [ItemID]) async throws {
        try await store.writer.write { database in
            for id in ids {
                let next = try Int.fetchOne(database, sql: "SELECT COALESCE(MAX(pinOrder), -1) + 1 FROM item WHERE isPinned = 1") ?? 0
                try database.execute(sql: "UPDATE item SET isPinned = 1, pinOrder = ? WHERE id = ?", arguments: [next, id.rawValue])
            }
        }
    }

    /// Sets the v2 columns directly in the database (independent of the APIs under test).
    static func protect(_ store: HistoryStore, _ ids: [ItemID]) async throws {
        try await store.writer.write { database in
            for id in ids {
                try database.execute(sql: "UPDATE item SET isProtected = 1 WHERE id = ?", arguments: [id.rawValue])
            }
        }
    }

    static func makeSnippets(_ store: HistoryStore, _ ids: [ItemID]) async throws {
        try await store.writer.write { database in
            for id in ids {
                try database.execute(sql: "UPDATE item SET collection = 'snippet' WHERE id = ?", arguments: [id.rawValue])
            }
        }
    }

    static func itemCount(_ store: HistoryStore) async throws -> Int {
        try await store.writer.read { database in
            try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM item") ?? -1
        }
    }

    static func itemCount(_ store: HistoryStore, pinned: Bool) async throws -> Int {
        try await store.writer.read { database in
            try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM item WHERE isPinned = ?", arguments: [pinned]) ?? -1
        }
    }

    static func representationCount(_ store: HistoryStore, item: ItemID? = nil) async throws -> Int {
        try await store.writer.read { database in
            if let item {
                return try Int
                    .fetchOne(database, sql: "SELECT COUNT(*) FROM representation WHERE itemId = ?", arguments: [item.rawValue]) ?? -1
            }
            return try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM representation") ?? -1
        }
    }

    static func titles(_ store: HistoryStore, sort: ClipShared.SortOrder = .lastCopied) async throws -> [String] {
        try await store.summaries(sort: sort).map(\.title)
    }
}

struct InjectedFault: Error {}
