import Foundation
import Testing
@testable import ClipSearch

/// The case-relation table behind exact search's non-ASCII fast path (NFR-02, NFR-07).
struct CaseRelationsTests {
    /// Every scalar's Foundation case folding is the scalar itself or made of the
    /// scalar and its table targets: exhaustively in planes 0 and 1, and above them
    /// (where no scalar has a case mapping) on every 61st scalar.
    @Test func testTableCoversFoundationFolding() {
        var uncovered: [String] = []
        let above = stride(from: CaseRelations.highestCasedScalar + 1, through: 0x10FFFF, by: 61)
        for value in Array(0 ... CaseRelations.highestCasedScalar) + above {
            guard let scalar = Unicode.Scalar(value) else { continue }
            let folded = String(scalar).folding(options: .caseInsensitive, locale: nil).unicodeScalars
            let allowed = Set([value] + CaseRelations.targets(of: scalar))
            if !folded.allSatisfy({ allowed.contains($0.value) }) {
                uncovered.append(String(value, radix: 16))
            }
        }
        #expect(uncovered.isEmpty, "\(uncovered.count) scalars fold outside the table: \(uncovered.prefix(10))")
    }

    @Test func testRelatedScalars() {
        func related(_ scalar: Unicode.Scalar) -> Set<UInt32> {
            CaseRelations.related(to: scalar)
        }
        func values(_ scalars: Unicode.Scalar...) -> Set<UInt32> {
            Set(scalars.map(\.value))
        }
        #expect(related("é") == values("é", "É"))
        #expect(related("Σ").isSuperset(of: values("σ", "ς", "Σ")))
        #expect(related("ς").contains(Unicode.Scalar("Σ").value))
        #expect(related("\u{10400}").contains(0x10428), "Deseret, an astral case pair")
        #expect(related("Ꭰ").contains(0xAB70), "Cherokee folds both ways")
        #expect(related("ß").contains(Unicode.Scalar("s").value), "ß folds to ss")
        #expect(related("日") == values("日"), "a caseless scalar relates only to itself")
        #expect(related("😀") == [0x1F600])
    }
}
