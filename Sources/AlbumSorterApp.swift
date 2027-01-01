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
            .task {
                PhotoShare.removeCopies()
                await model.reload()
                #if targetEnvironment(simulator)
                if SelfTest.isRequested { await SelfTest.run(model) }
                #endif
            }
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
            ProgressView("Counting your photos and videos")
                .font(.footnote)
        case .needsPermission:
            MessageView(
                icon: "photo.on.rectangle.angled",
                title: "Sort your photos into albums",
                message: "Swipe through the photos and videos that aren't in an album yet, and tap an album to file each one. The app never deletes or edits them.",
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
            OverviewView(model: model)
                .tabItem { Label("Home", systemImage: "house") }
                .tag(SorterModel.Tab.home)
            OrganizeView(model: model)
                .tabItem { Label("Organize", systemImage: "rectangle.stack") }
                .tag(SorterModel.Tab.organize)
            LibraryView(model: model)
                .tabItem { Label("Photos", systemImage: "square.grid.2x2") }
                .tag(SorterModel.Tab.photos)
            AlbumsView(model: model)
                .tabItem { Label("Albums", systemImage: "folder") }
                .tag(SorterModel.Tab.albums)
        }
    }
}
