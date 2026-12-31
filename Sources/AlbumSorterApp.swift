import SwiftUI

@main
struct AlbumSorterApp: App {
    @StateObject private var model = SorterModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .tint(Theme.accent)
                .onChange(of: scenePhase) { phase in
                    // Photos or albums may have changed while the app was away.
                    if phase == .active {
                        Task { await model.reload() }
                    }
                }
        }
    }
}

struct RootView: View {
    @ObservedObject var model: SorterModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.page.ignoresSafeArea())
            .task { await model.reload() }
            .alert("Something went wrong", isPresented: $model.isShowingError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage)
            }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView("Counting your photos")
                .font(.footnote)
        case .needsPermission:
            MessageView(
                icon: "photo.on.rectangle.angled",
                title: "Sort your photos into albums",
                message: "Swipe through the photos that aren't in an album yet, and tap an album to file each one. Your photos stay in your library, and the app never deletes them.",
                actionTitle: "Allow photo access"
            ) {
                Task { await model.requestAccess() }
            }
        case .noAccess(let isLimited):
            MessageView(
                icon: "lock",
                title: "Full photo access is needed",
                message: isLimited
                    ? "iOS hides your albums from apps that can only see selected photos. In Settings, open Photos and choose Full Access."
                    : "In Settings, open Photos and choose Full Access.",
                actionTitle: "Open Settings"
            ) {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
        case .ready:
            tabs
        }
    }

    private var tabs: some View {
        TabView(selection: $model.tab) {
            OrganizeView(model: model)
                .tabItem { Label("Organize", systemImage: "rectangle.stack") }
                .tag(SorterModel.Tab.organize)
            LibraryView(model: model)
                .tabItem { Label("Photos", systemImage: "square.grid.2x2") }
                .tag(SorterModel.Tab.photos)
            AlbumsView(model: model)
                .tabItem { Label("Albums", systemImage: "folder") }
                .tag(SorterModel.Tab.albums)
            OverviewView(model: model)
                .tabItem { Label("Progress", systemImage: "chart.bar") }
                .tag(SorterModel.Tab.progress)
        }
    }
}
