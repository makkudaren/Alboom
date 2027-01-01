import UIKit

/// Opens Apple's Photos app. This only follows a link, so it can't change anything
/// in the library.
@MainActor
enum PhotosApp {
    /// Apple has no link to one photo or album, so Photos opens where it was last used.
    static func open() {
        guard let url = URL(string: "photos-redirect://") else { return }
        UIApplication.shared.open(url)
    }
}
