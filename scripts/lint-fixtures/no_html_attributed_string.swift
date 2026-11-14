// Fixture: exactly one `no_html_attributed_string` violation.
import AppKit

func render(_ data: Data) throws -> NSAttributedString {
    try NSAttributedString(
        data: data,
        options: [.documentType: NSAttributedString.DocumentType.html],
        documentAttributes: nil
    )
}
