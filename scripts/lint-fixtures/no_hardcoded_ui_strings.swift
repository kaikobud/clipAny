// Fixture: exactly one `no_hardcoded_ui_strings` violation.
import SwiftUI

struct HardcodedView: View {
    var body: some View {
        VStack {
            Text("Hello")
            Text(String(localized: "Hello", comment: "Localised."))
            Text("Hello", comment: "A LocalizedStringKey with a comment.")
            Text("⌘1")
        }
    }
}
