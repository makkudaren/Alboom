import MapKit
import Photos
import SwiftUI

/// The details of one photo or video, like the info panel in Photos.
struct InfoView: View {
    let asset: PHAsset
    let albumNames: String?
    let onClose: () -> Void

    private typealias Row = PhotoDetails.Camera.Row

    @State private var file: PhotoDetails.File?
    @State private var camera: PhotoDetails.Camera?

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(
                title: "Details",
                subtitle: asset.creationDate?.formatted(date: .complete, time: .shortened) ?? "No date",
                onClose: onClose)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    rows(generalRows)
                    if let camera, !camera.rows.isEmpty {
                        heading("Camera")
                        rows(camera.rows)
                    }
                    if let coordinate = asset.location?.coordinate {
                        heading("Location")
                        LocationMap(coordinate: coordinate)
                            .frame(height: 160)
                            .card()
                            .accessibilityHidden(true)
                        Text(String(format: "%.4f, %.4f", coordinate.latitude, coordinate.longitude))
                            .font(.caption)
                            .foregroundColor(Theme.secondaryText)
                    }
                }
                .padding(16)
            }
            footer
        }
        .background(Theme.page.ignoresSafeArea())
        .task {
            file = await PhotoDetails.file(of: asset)
            camera = await PhotoDetails.camera(of: asset)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(photosHint)
                .font(.caption)
                .foregroundColor(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                PhotosApp.open(at: asset)
            } label: {
                Text("Open Photos")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(16)
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
    }

    private var photosHint: String {
        let hint = "Photos may open on your recent items instead of this one."
        guard let date = asset.creationDate else { return hint }
        return hint + " Look for \(date.formatted(date: .abbreviated, time: .shortened))."
    }

    private var generalRows: [Row] {
        var rows: [Row] = []
        func add(_ name: String, _ value: String?) {
            if let value { rows.append(Row(name: name, value: value)) }
        }
        add("Name", file?.name)
        add("Type", file?.type)
        add("Size", (file?.byteCount ?? camera?.byteCount)?.formatted(.byteCount(style: .file)))
        add("Resolution", resolution)
        if asset.mediaType == .video { add("Length", asset.durationText) }
        add("Frame rate", camera?.frameRate.map {
            "\($0.formatted(.number.precision(.fractionLength(0)))) fps"
        })
        add("Albums", albumNames ?? "Not in an album")
        return rows
    }

    private var resolution: String {
        let megapixels = Double(asset.pixelWidth * asset.pixelHeight) / 1_000_000
        return "\(asset.pixelWidth) \u{00D7} \(asset.pixelHeight) "
            + "(\(megapixels.formatted(.number.precision(.fractionLength(1)))) MP)"
    }

    private func heading(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
            .padding(.bottom, -8)
    }

    private func rows(_ rows: [Row]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(row.name)
                        .foregroundColor(Theme.secondaryText)
                    Spacer(minLength: 0)
                    Text(row.value)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .textSelection(.enabled)
                }
                .font(.footnote)
                .padding(.vertical, 11)
                .overlay(alignment: .top) {
                    if row.id != rows.first?.id { Theme.hairline.frame(height: 1) }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 12)
        .card()
    }
}

/// A still map with a pin.
private struct LocationMap: UIViewRepresentable {
    let coordinate: CLLocationCoordinate2D

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.isUserInteractionEnabled = false
        map.region = MKCoordinateRegion(
            center: coordinate, latitudinalMeters: 1500, longitudinalMeters: 1500)
        let pin = MKPointAnnotation()
        pin.coordinate = coordinate
        map.addAnnotation(pin)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {}
}
