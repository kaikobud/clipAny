import ClipShared
import Foundation

// MARK: Save image (F-68)

public extension PreviewModel {
    /// The preview is open on an image item: ⌘S and "Save Image…" save it.
    var canSaveImage: Bool {
        isOpen && summary?.kind == .image && item == summary?.id
    }

    /// The name the save panel suggests for the shown item, ".png" included.
    var suggestedImageFileName: String? {
        summary.map { Self.imageFileName(customTitle: $0.customTitle, title: $0.title) }
    }

    /// "Save Image…": asks the app to save the shown image.
    func saveImage() async {
        guard canSaveImage else { return }
        await onSaveImage?()
    }

    /// The custom title, else the title, as a file name: `/`, `:` and control
    /// characters become "-", surrounding spaces and leading dots go (no hidden file),
    /// at most 100 characters; "Image" when nothing is left. Always ends in ".png".
    static func imageFileName(customTitle: String?, title: String) -> String {
        let name = [customTitle, title].lazy.compactMap { $0.map(fileNameStem) }.first { !$0.isEmpty } ?? ""
        return (name.isEmpty ? "Image" : name) + ".png"
    }

    private static func fileNameStem(_ title: String) -> String {
        let replaced = String(title.map { character in
            let isControl = character.unicodeScalars.contains { $0.properties.generalCategory == .control }
            return character == "/" || character == ":" || isControl ? "-" : character
        })
        let visible = replaced.trimmingCharacters(in: .whitespacesAndNewlines).drop { $0 == "." }
        return String(visible.prefix(100)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
