import ClipShared
import GRDB

public extension HistoryStore {
    /// Every item as a search document. Text and OCR text are capped at the first
    /// 100,000 characters (NFR-06); the title is the custom title if set.
    func searchDocuments() async throws -> [SearchDocument] {
        let limit = NewClip.searchTextLimit
        return try await writer.read { database in
            try Row.fetchAll(
                database,
                sql: """
                SELECT id, title, customTitle, substr(searchText, 1, ?) AS text, substr(ocrText, 1, ?) AS ocr
                FROM item ORDER BY id
                """,
                arguments: [limit, limit]
            ).map { row in
                let title: String = row["title"]
                let customTitle: String? = row["customTitle"]
                let text: String = row["text"]
                let ocr: String? = row["ocr"]
                return SearchDocument(
                    id: ItemID(row["id"]),
                    title: customTitle ?? title,
                    text: String(text.prefix(limit)),
                    ocrText: ocr.map { String($0.prefix(limit)) }
                )
            }
        }
    }
}
