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
            .gives(when: configuration.isPressed)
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
            .gives(when: configuration.isPressed)
    }
}

/// For a card that is a button as a whole.
struct CardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.gives(when: configuration.isPressed)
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

extension View {
    /// Shrinks slightly while pressed.
    fileprivate func gives(when isPressed: Bool) -> some View {
        scaleEffect(isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: isPressed)
    }

    /// Jumps a little when the value changes, to show where something went.
    func bumps<Value: Equatable>(when value: Value) -> some View {
        modifier(Bump(value: value))
    }
}

private struct Bump<Value: Equatable>: ViewModifier {
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLarge = false

    func body(content: Content) -> some View {
        content
            .scaleEffect(isLarge ? 1.18 : 1)
            .onChange(of: value) { _ in
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 0.1)) { isLarge = true }
                Task {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { isLarge = false }
                }
            }
    }
}

/// For screens that bring their own animation.
func withoutAnimation(_ change: () -> Void) {
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, change)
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
    var track = Theme.hairline

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(Theme.accent)
                    .frame(width: proxy.size.width * min(1, max(0, fraction)))
                    .animation(.easeOut(duration: 0.25), value: fraction)
            }
        }
        .frame(height: height)
        // The numbers next to the bar say the same thing.
        .accessibilityHidden(true)
    }
}

/// The bar at the top of a screen, with a Done button when it's a sheet, or an arrow
/// to go back.
struct ScreenHeader<Actions: View>: View {
    let title: String
    let subtitle: String
    let onBack: (() -> Void)?
    let onClose: (() -> Void)?
    /// Buttons on the right, before Done.
    let actions: Actions

    init(
        title: String,
        subtitle: String,
        onBack: (() -> Void)? = nil,
        onClose: (() -> Void)? = nil,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.subtitle = subtitle
        self.onBack = onBack
        self.onClose = onClose
        self.actions = actions()
    }

    var body: some View {
        HStack(spacing: 8) {
            if let onBack {
                Button(action: onBack) {
                    Image(systemName: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Back")
                // The arrow lines up with the titles of other screens.
                .padding(.horizontal, -12)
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
            .frame(maxWidth: .infinity, alignment: .leading)

            actions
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

extension ScreenHeader where Actions == EmptyView {
    init(title: String, subtitle: String, onClose: (() -> Void)? = nil) {
        self.init(title: title, subtitle: subtitle, onClose: onClose, actions: { EmptyView() })
    }
}

/// A short message at the bottom that goes away by itself.
struct NoticeView: View {
    let notice: SorterModel.Notice
    let onEnd: () -> Void

    var body: some View {
        Text(notice.text)
            .font(.footnote.weight(.medium))
            .foregroundColor(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 40)
            .background(RoundedRectangle(cornerRadius: 8).fill(.black))
            .padding(.bottom, 12)
            .allowsHitTesting(false)
            .task(id: notice.id) {
                UIAccessibility.post(notification: .announcement, argument: notice.text)
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                // A newer notice cancels this task and gets its own time.
                if !Task.isCancelled { onEnd() }
            }
            .transition(.opacity.combined(with: .move(edge: .bottom)))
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
