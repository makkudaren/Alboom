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
                message: "Album Sorter shows you each photo that isn't in an album yet, and you pick where it goes. Your photos stay on your device and are never deleted.",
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
            if let group = model.openGroup {
                SorterView(model: model, group: group)
            } else {
                HomeView(model: model)
            }
        }
    }
}
