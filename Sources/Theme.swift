import SwiftUI

enum Theme {
    static let accent = Color(uiColor: UIColor(hex: 0x0D99FF))
    static let page = dynamic(light: 0xF5F5F5, dark: 0x1E1E1E)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x2C2C2C)
    static let pressed = dynamic(light: 0xF0F0F0, dark: 0x383838)
    static let hairline = dynamic(light: 0xE6E6E6, dark: 0x444444)
    static let border = dynamic(light: 0xD9D9D9, dark: 0x545454)
    static let secondaryText = dynamic(light: 0x6B6B6B, dark: 0xB3B3B3)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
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

/// The bar at the top of each screen, with an optional back button.
struct ScreenHeader: View {
    let title: String
    let subtitle: String
    var onBack: (() -> Void)?

    var body: some View {
        HStack(spacing: 4) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Back to overview")
            }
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
        }
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(.leading, onBack == nil ? 16 : 4)
        .padding(.trailing, 16)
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
