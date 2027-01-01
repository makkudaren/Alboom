import MapKit
import Photos
import SwiftUI

/// The details of one photo or video, like the info panel in Photos.
struct InfoView: View {
    let asset: PHAsset
    let albumNames: String?
    var canOrganize = true
    /// Goes to this one in Organize. Nil if it's already open there.
    var onOrganize: (() -> Void)?
    let onClose: () -> Void

    private typealias Row = PhotoDetails.Camera.Row

    @State private var file: PhotoDetails.File?
    @State private var camera: PhotoDetails.Camera?
    /// Set while a copy to share is being made.
    @State private var sharing: Task<Void, Never>?
    /// How much has come from iCloud, if it wasn't on the phone.
    @State private var downloaded: Double?
    @State private var shareProblem: String?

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
        .onDisappear { sharing?.cancel() }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(shareProblem ?? "The file you share includes its details, such as where it was taken.")
                .font(.caption)
                .foregroundColor(shareProblem == nil ? Theme.secondaryText : Theme.danger)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if let onOrganize {
                    Button(action: onOrganize) {
                        Text("Organize from here")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(!canOrganize)
                    .accessibilityHint("Opens the Organize tab, starting with this one")
                }
                Button(action: share) {
                    shareLabel
                        .frame(maxWidth: .infinity)
                }
                .disabled(sharing != nil)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .buttonStyle(SecondaryButtonStyle())
        }
        .padding(16)
        .background(Theme.surface.ignoresSafeArea(edges: .bottom))
    }

    @ViewBuilder
    private var shareLabel: some View {
        if sharing == nil {
            Label("Share", systemImage: "square.and.arrow.up")
        } else {
            HStack(spacing: 8) {
                ProgressView()
                if let downloaded, downloaded < 1 {
                    Text("Downloading \(Int(downloaded * 100))%")
                        .monospacedDigit()
                } else {
                    Text("Getting it ready")
                }
            }
        }
    }

    @MainActor
    private func share() {
        shareProblem = nil
        downloaded = nil
        sharing = Task { @MainActor in
            do {
                let file = try await PhotoShare.copy(of: asset) { progress in
                    Task { @MainActor in downloaded = progress }
                }
                PhotoShare.present(file)
            } catch is CancellationError {
                // The details were closed.
            } catch {
                shareProblem = "This couldn't be shared. Check your connection and free storage, then try again."
            }
            sharing = nil
        }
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
