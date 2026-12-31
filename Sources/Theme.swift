import SwiftUI

/// The app is always dark, so that photos stand out. Info.plist sets this too.
enum Theme {
    static let accent = Color(uiColor: UIColor(hex: 0x0D99FF))
    static let danger = Color(uiColor: UIColor(hex: 0xF24822))
    static let page = Color(uiColor: UIColor(hex: 0x141414))
    static let surface = Color(uiColor: UIColor(hex: 0x1E1E1E))
    static let pressed = Color(uiColor: UIColor(hex: 0x2C2C2C))
    static let hairline = Color(uiColor: UIColor(hex: 0x383838))
    static let border = Color(uiColor: UIColor(hex: 0x545454))
    static let secondaryText = Color(uiColor: UIColor(hex: 0xB3B3B3))
}

private extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1)
    }
}

extension View {
    func card() -> some View {
        background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.hairline, lineWidth: 1))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote.weight(.medium))
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.8 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote.weight(.medium))
            .foregroundColor(.primary)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(configuration.isPressed ? Theme.pressed : Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.border, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.45)
    }
}

struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundColor(.primary)
            .background(configuration.isPressed ? Theme.pressed : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 5))
    }
}

/// Marks something as included: a check in a circle.
struct Tick: View {
    var systemImage = "checkmark"
    var color = Theme.accent

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(.white)
            .frame(width: 20, height: 20)
            .background(Circle().fill(color))
            .accessibilityHidden(true)
    }
}

/// A small labelled on/off switch, for rows that are too tight for a Toggle.
struct CompactSwitch: View {
    let title: String
    let isOn: Bool
    let onChange: (Bool) -> Void

    var body: some View {
        Button {
            onChange(!isOn)
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .foregroundColor(isOn ? .primary : Theme.secondaryText)
                Capsule()
                    .fill(isOn ? Theme.accent : Theme.border)
                    .frame(width: 34, height: 20)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle()
                            .fill(.white)
                            .frame(width: 16, height: 16)
                            .padding(2)
                    }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

struct ProgressBar: View {
    let fraction: Double
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.hairline)
                Capsule().fill(Theme.accent)
                    .frame(width: proxy.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: height)
        // The numbers next to the bar say the same thing.
        .accessibilityHidden(true)
    }
}

/// The bar at the top of a screen, with a Done button when it's a sheet.
struct ScreenHeader: View {
    let title: String
    let subtitle: String
    var onClose: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(Theme.secondaryText)
                    .monospacedDigit()
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)

            if let onClose {
                Button("Done", action: onClose)
                    .font(.footnote.weight(.medium))
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .background(Theme.surface.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { Theme.hairline.frame(height: 1) }
    }
}

/// A centred icon, message and button for screens with no photo to show.
struct MessageView: View {
    let icon: String
    let title: String
    let message: String
    let actionTitle: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(Theme.secondaryText)
                .frame(width: 40, height: 40)
                .background(Theme.pressed)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(message)
                .font(.footnote)
                .foregroundColor(Theme.secondaryText)
            Button(actionTitle, action: action)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 8)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 320)
        .padding(16)
    }
}
