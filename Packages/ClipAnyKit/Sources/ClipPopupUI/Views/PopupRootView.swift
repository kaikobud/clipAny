import ClipSettings
import SwiftUI

/// The popup's content (ADR-0006): header, search field, list (or an empty state) and
/// footer, each shown per the Appearance settings (``PopupChrome``, F-17, F-53).
public struct PopupRootView: View {
    @Bindable var viewModel: PopupViewModel
    let settings: SettingsStore
    let searchField: SearchFieldController
    let thumbnails: ThumbnailCache
    let appIcons: AppIconCache
    let productName: String
    let contrast: DisplayContrast

    public init(
        viewModel: PopupViewModel,
        settings: SettingsStore,
        searchField: SearchFieldController,
        thumbnails: ThumbnailCache,
        appIcons: AppIconCache,
        productName: String,
        contrast: DisplayContrast
    ) {
        self.viewModel = viewModel
        self.settings = settings
        self.searchField = searchField
        self.thumbnails = thumbnails
        self.appIcons = appIcons
        self.productName = productName
        self.contrast = contrast
    }

    public var body: some View {
        let chrome = PopupChrome(settings: settings, showsSearchField: showsSearchField)
        VStack(spacing: 0) {
            if chrome.showsHeader {
                HeaderView(title: viewModel.showsSnippets ? Self.snippetsTitle : productName)
            }
            // Always in the view, so it keeps key focus; collapsed while hidden (F-17 AC3).
            SearchFieldView(viewModel: viewModel, controller: searchField, isRevealed: showsSearchField)
                .padding(.horizontal, 8)
                .frame(height: showsSearchField ? PopupLayout.searchFieldHeight : 0)
                .opacity(showsSearchField ? 1 : 0)
                .clipped()
            Divider()
            let listState = viewModel.listState
            if let message = listState.message {
                ListMessageView(message: message, identifier: listState.identifier)
            } else {
                HistoryListView(
                    viewModel: viewModel,
                    options: RowDisplayOptions(settings: settings, increaseContrast: contrast.isIncreased),
                    thumbnails: thumbnails,
                    appIcons: appIcons
                )
            }
            if let notice = viewModel.shownNotice {
                Divider()
                PopupNoticeView(notice: notice)
            }
            if chrome.showsFooter {
                Divider()
                FooterView(productName: productName) { action in
                    Task { await viewModel.perform(action) }
                }
            }
        }
        .frame(
            minWidth: PopupLayout.minimumWidth,
            maxWidth: .infinity,
            minHeight: chrome.minimumHeight,
            maxHeight: .infinity
        )
        .background(.regularMaterial)
        // The title bar is hidden and has no buttons (ADR-0006): the content starts
        // at the panel's top edge instead of below an empty title-bar band.
        .ignoresSafeArea(.container, edges: .top)
    }

    private var showsSearchField: Bool {
        viewModel.showsSearchField
    }
}

/// The list area's message: loading, an empty history, or no results. Text only (no
/// spinner), so it costs nothing to draw, respects Reduce Motion, and never takes
/// key focus from the search field. The primary label colour: on the popup's material
/// `.secondary` is below the 4.5:1 contrast the accessibility audit asks for (NFR-14).
struct ListMessageView: View {
    let message: String
    let identifier: String

    var body: some View {
        VStack {
            Spacer()
            Text(message)
                .multilineTextAlignment(.center)
                .padding()
                .accessibilityLabel(message)
                .accessibilityIdentifier(identifier)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

extension PopupRootView {
    /// The header's title while ⌘0 shows the snippets (F-64 AC2).
    static let snippetsTitle = String(localized: "Snippets", comment: "Popup header while ⌘0 shows the snippets (F-64).")
}
