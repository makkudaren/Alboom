import Photos
import UIKit

/// Opens Apple's Photos app. This only follows a link, so it can't change anything
/// in the library.
@MainActor
enum PhotosApp {
    /// Apple has no official link to one photo or album. This one opens the recent
    /// items and asks for the photo there, which iOS may ignore. Without a photo, or
    /// if iOS refuses the link, Photos opens where it was last used.
    static func open(at photo: PHAsset? = nil) {
        // The rest of the identifier only means something inside PhotoKit.
        let uuid = photo?.localIdentifier.prefix { $0 != "/" }
        Task {
            if let uuid,
               await follow("photos-navigation://album?name=recents&revealassetuuid=\(uuid)") {
                return
            }
            _ = await follow("photos-redirect://")
        }
    }

    /// Returns whether iOS accepted the link.
    private static func follow(_ link: String) async -> Bool {
        guard let url = URL(string: link) else { return false }
        return await UIApplication.shared.open(url)
    }
}
