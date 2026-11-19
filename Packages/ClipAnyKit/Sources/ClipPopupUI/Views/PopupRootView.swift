import ClipSettings
import SwiftUI

/// The popup's content (ADR-0006): header, search field, list (or an empty state) and
/// footer, each shown per the Appearance settings (F-17, F-53).
public struct PopupRootView: View {
    @Bindable var viewModel: PopupViewModel
    let settings: SettingsStore
    let searchField: SearchFieldController
    let thumbnails: ThumbnailCache
    let appIcons: AppIconCache
    let productName: String

    public init(
        viewModel: PopupViewModel,
        settings: SettingsStore,
        searchField: SearchFieldController,
        thumbnails: ThumbnailCache,
        appIcons: AppIconCache,
        productName: String
    ) {
        self.viewModel = viewModel
        self.settings = settings
        self.searchField = searchField
        self.thumbnails = thumbnails
        self.appIcons = appIcons
        self.productName = productName
    }

    public var body: some View {
        VStack(spacing: 0) {
            if settings.showHeader {
                HeaderView(title: productName)
            }
            // Always in the view, so it keeps key focus; collapsed while hidden (F-17 AC3).
            SearchFieldView(viewModel: viewModel, controller: searchField, isRevealed: showsSearchField)
                .padding(.horizontal, 8)
                .frame(height: showsSearchField ? PopupLayout.searchFieldHeight : 0)
                .opacity(showsSearchField ? 1 : 0)
                .clipped()
            Divider()
            if viewModel.rows.isEmpty {
                emptyState
            } else {
                HistoryListView(
                    viewModel: viewModel,
                    imageHeight: settings.imageHeight,
                    highlightStyle: settings.highlightStyle,
                    thumbnails: thumbnails,
                    appIcons: appIcons,
                    showAppIcons: settings.showAppIcons
                )
            }
            if settings.showFooter {
                Divider()
                FooterView(productName: productName) { action in
                    Task { await viewModel.perform(action) }
                }
            }
        }
        .frame(
            minWidth: PopupLayout.minimumWidth,
            maxWidth: .infinity,
            minHeight: PopupLayout.minimumHeight(
                showHeader: settings.showHeader,
                showSearchField: showsSearchField,
                showFooter: settings.showFooter
            ),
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

    private var emptyState: some View {
        VStack {
            Spacer()
            Text(emptyMessage)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding()
                .accessibilityIdentifier(viewModel.noResults ? "noResults" : "emptyHistory")
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private var emptyMessage: String {
        if viewModel.noResults {
            String(localized: "No results", comment: "Popup: the search matches no item.")
        } else {
            String(localized: "No history yet. Copy something to see it here.", comment: "Popup: the history is empty.")
        }
    }
}
