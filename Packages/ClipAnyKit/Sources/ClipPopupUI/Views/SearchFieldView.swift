import AppKit
import SwiftUI

/// `NSSearchField` in SwiftUI (ADR-0006): a SwiftUI `TextField` exposes neither
/// marked text nor reliable first-responder control on macOS 14.
///
/// With "Show search field: During search" the field stays in the view, focused but
/// collapsed to no height and transparent, until there is a query or IME composition
/// (F-17 AC3). So the first key typed goes into the field as usual, IME included,
/// and the field appears with it. While collapsed it has no size, so it isn't in
/// the accessibility tree either.
struct SearchFieldView: NSViewRepresentable {
    let viewModel: PopupViewModel
    let controller: SearchFieldController
    let isRevealed: Bool

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        context.coordinator.configure(field)
        return field
    }

    func updateNSView(_ field: NSSearchField, context _: Context) {
        controller.field = field
        if field.stringValue != viewModel.query, !controller.hasMarkedText {
            field.stringValue = viewModel.query
        }
    }

    /// No height while collapsed; otherwise the field's own height.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSSearchField, context _: Context) -> CGSize? {
        CGSize(width: proposal.width ?? field.intrinsicContentSize.width, height: isRevealed ? field.intrinsicContentSize.height : 0)
    }

    func makeCoordinator() -> SearchFieldCoordinator {
        SearchFieldCoordinator(viewModel: viewModel, controller: controller)
    }
}
