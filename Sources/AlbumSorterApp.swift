import SwiftUI

// Skeleton app: one screen, no photo access yet.
// Its only job is to prove that the build -> simulator -> .ipa pipeline works.

@main
struct AlbumSorterApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

struct ContentView: View {
    @State private var taps = 0

    var body: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 64))
                .foregroundStyle(.tint)
                .accessibilityHidden(true)

            Text("Album Sorter")
                .font(.largeTitle.bold())

            Text("Skeleton build. If you can see this, the pipeline works.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Spacer()

            Button {
                taps += 1
            } label: {
                Text(buttonTitle)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityHint("Counts your taps")
        }
        .padding(16)
    }

    private var buttonTitle: String {
        switch taps {
        case 0: return "Tap me"
        case 1: return "Tapped once"
        default: return "Tapped \(taps) times"
        }
    }
}
