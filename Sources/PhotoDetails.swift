import AVFoundation
import ImageIO
import Photos
import UniformTypeIdentifiers

/// Reads what the details screen shows. Nothing here changes the photo or video.
enum PhotoDetails {
    struct File {
        var name: String?
        var type: String?
        var byteCount: Int64?
    }

    struct Camera {
        struct Row: Identifiable {
            let name: String
            let value: String
            var id: String { name }
        }

        var rows: [Row] = []
        var frameRate: Double?
        /// The size of the file that was read, if the library didn't say.
        var byteCount: Int64?
    }

    static func file(of asset: PHAsset) async -> File {
        let resources = PHAssetResource.assetResources(for: asset)
        let original = resources.first { $0.type == .photo || $0.type == .video } ?? resources.first
        // An edited item keeps its original, but the edited version is what's shown.
        let shown = resources.first { $0.type == .fullSizePhoto || $0.type == .fullSizeVideo }
            ?? original

        let type = shown.flatMap { UTType($0.uniformTypeIdentifier)?.localizedDescription }
        let parts = [type, kind(of: asset)].compactMap { $0 }
        return File(
            name: original?.originalFilename,
            type: parts.isEmpty ? nil : parts.joined(separator: ", "),
            byteCount: shown.flatMap(byteCount))
    }

    /// Opens the file to read the camera settings. This downloads a photo that's
    /// only in iCloud, but not a video, because those can be very large.
    static func camera(of asset: PHAsset) async -> Camera {
        asset.mediaType == .video ? await videoCamera(of: asset) : await photoCamera(of: asset)
    }

    private static func kind(of asset: PHAsset) -> String? {
        let subtypes = asset.mediaSubtypes
        if subtypes.contains(.photoLive) { return "Live Photo" }
        if subtypes.contains(.photoScreenshot) { return "screenshot" }
        if subtypes.contains(.photoPanorama) { return "panorama" }
        if subtypes.contains(.photoDepthEffect) { return "portrait" }
        if subtypes.contains(.videoHighFrameRate) { return "slow motion" }
        if subtypes.contains(.videoTimelapse) { return "time-lapse" }
        return nil
    }

    /// PhotoKit has the size but doesn't document it, so check that it's there.
    private static func byteCount(of resource: PHAssetResource) -> Int64? {
        guard resource.responds(to: Selector(("fileSize"))),
              let size = (resource.value(forKey: "fileSize") as? NSNumber)?.int64Value,
              size > 0
        else { return nil }
        return size
    }

    // MARK: - Photos

    private static func photoCamera(of asset: PHAsset) async -> Camera {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        let data: Data? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(
                for: asset, options: options
            ) { data, _, _, _ in
                continuation.resume(returning: data)
            }
        }
        guard let data else { return Camera() }

        var camera = Camera(byteCount: Int64(data.count))
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return camera }
        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]

        func add(_ name: String, _ value: String?) {
            if let value, !value.isEmpty { camera.rows.append(.init(name: name, value: value)) }
        }
        add("Camera", model(
            make: tiff[kCGImagePropertyTIFFMake] as? String,
            model: tiff[kCGImagePropertyTIFFModel] as? String))
        add("Lens", exif[kCGImagePropertyExifLensModel] as? String)
        add("Aperture", (exif[kCGImagePropertyExifFNumber] as? Double).map {
            "\u{0192}/\($0.formatted(.number.precision(.fractionLength(0...1))))"
        })
        add("Shutter speed", (exif[kCGImagePropertyExifExposureTime] as? Double).flatMap(shutterSpeed))
        add("ISO", (exif[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first.map(String.init))
        let focalLength = exif[kCGImagePropertyExifFocalLenIn35mmFilm] as? Double
            ?? exif[kCGImagePropertyExifFocalLength] as? Double
        add("Focal length", focalLength.map {
            "\($0.formatted(.number.precision(.fractionLength(0...1)))) mm"
        })
        return camera
    }

    private static func model(make: String?, model: String?) -> String? {
        guard let model else { return make }
        guard let make, !model.lowercased().hasPrefix(make.lowercased()) else { return model }
        return "\(make) \(model)"
    }

    private static func shutterSpeed(_ seconds: Double) -> String? {
        guard seconds > 0 else { return nil }
        if seconds >= 1 { return "\(seconds.formatted(.number.precision(.fractionLength(0...1)))) s" }
        return "1/\(Int((1 / seconds).rounded())) s"
    }

    // MARK: - Videos

    private static func videoCamera(of asset: PHAsset) async -> Camera {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = false
        let video: AVAsset? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                continuation.resume(returning: video)
            }
        }
        guard let video else { return Camera() }

        var camera = Camera()
        if let track = try? await video.loadTracks(withMediaType: .video).first,
           let rate = try? await track.load(.nominalFrameRate), rate > 0 {
            camera.frameRate = Double(rate)
        }
        let metadata = (try? await video.load(.commonMetadata)) ?? []
        let name = model(
            make: await text(.commonIdentifierMake, in: metadata),
            model: await text(.commonIdentifierModel, in: metadata))
        if let name { camera.rows.append(.init(name: "Camera", value: name)) }
        return camera
    }

    private static func text(
        _ identifier: AVMetadataIdentifier, in metadata: [AVMetadataItem]
    ) async -> String? {
        guard let item = AVMetadataItem.metadataItems(
            from: metadata, filteredByIdentifier: identifier).first
        else { return nil }
        return try? await item.load(.stringValue)
    }
}
