import ClipPopupUI
import Foundation

extension AppEnvironment {
    /// NFR-19 measurement (DEBUG UI tests): the hotkey pressed as soon as the hotkeys
    /// exist. The popup opens before the store is ready, in its loading state. Two
    /// commits are marked with what the list area showed in them (`PopupListState`):
    /// the popup's first one, and the first one after the history arrived.
    func openPopupOnLaunch(mark: (@MainActor (String) -> Void)?, value: (@MainActor (String, Int) -> Void)?) {
        let popup = popup
        let viewModel = viewModel
        popup.open(from: .hotkey)
        popup.afterNextCommit { mark?("firstPopup.\(viewModel.listState.rawValue)") }
        viewModel.onFirstSummaries = {
            popup.afterNextCommit {
                mark?("history.\(viewModel.listState.rawValue)")
                value?("rows", viewModel.rows.count)
            }
        }
    }
}

#if DEBUG
    extension AppEnvironment {
        /// T-077 measurement (DEBUG UI tests): marks the open popup's next commit with
        /// what its list area shows (`PopupListState`), and its rows.
        func markPopupCommit(mark: (@MainActor (String) -> Void)?, value: (@MainActor (String, Int) -> Void)?) {
            let viewModel = viewModel
            popup.afterNextCommit {
                mark?("popup.\(viewModel.listState.rawValue)")
                value?("rows", viewModel.rows.count)
            }
        }

        /// T-077 measurement (DEBUG UI tests): waits until the open preview has its body
        /// and marks the next commit with what it shows, and the original's size in pixels
        /// if it is an image. Marks nothing if the preview closes first.
        func markPreviewCommit(mark: @escaping @MainActor (String) -> Void, value: @escaping @MainActor (String, Int) -> Void) {
            let popup = popup
            let preview = viewModel.preview
            Task {
                while preview.isOpen, preview.body == nil {
                    try? await Task.sleep(for: .milliseconds(20))
                }
                guard preview.isOpen, let body = preview.body else { return }
                let pixelSize = preview.metadata?.pixelSize
                popup.afterNextCommit {
                    if let pixelSize {
                        value("previewPixelWidth", pixelSize.width)
                        value("previewPixelHeight", pixelSize.height)
                    }
                    mark("preview.\(Self.name(of: body))")
                }
            }
        }

        private static func name(of body: PreviewBody) -> String {
            switch body {
            case .text: "text"
            case .richText: "richText"
            case .image: "image"
            case .unavailable: "unavailable"
            }
        }
    }
#endif
