import Photos
import SwiftUI

/// Shows one photo, starting with a quick preview while the full version
/// loads or downloads from iCloud.
struct PhotoView: View {
    let asset: PHAsset
    @StateObject private var loader = PhotoLoader()

    var body: some View {
        // Color.clear takes the available space, so the layout stays put
        // whatever shape the photo is.
        Color.clear
            .overlay {
                if let image = loader.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                } else if loader.failed {
                    Text("This photo couldn't be loaded. If it's stored in iCloud, check your connection.")
                        .font(.footnote)
                        .foregroundColor(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                } else {
                    ProgressView()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(loader.failed ? "Photo couldn't be loaded" : "Photo to sort")
            .onAppear { loader.load(asset) }
            .onDisappear { loader.cancel() }
    }
}

@MainActor
private final class PhotoLoader: ObservableObject {
    @Published private(set) var image: UIImage?
    @Published private(set) var failed = false
    private var requestID: PHImageRequestID?

    func load(_ asset: PHAsset) {
        cancel()
        failed = false

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true

        requestID = PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 1400, height: 1400),
            contentMode: .aspectFit,
            options: options
        ) { [weak self] image, info in
            let hasError = info?[PHImageErrorKey] != nil
            // Photos calls this on the main thread for asynchronous requests.
            MainActor.assumeIsolated {
                if let image {
                    self?.image = image
                } else if hasError {
                    self?.failed = true
                }
            }
        }
    }

    func cancel() {
        if let requestID {
            PHImageManager.default().cancelImageRequest(requestID)
        }
        requestID = nil
    }
}
