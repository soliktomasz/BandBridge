import SwiftUI
import UIKit

/// Design tokens for the warm consumer world: warm tinted ground, white cards,
/// and one action colour that appears only on things you can press.
enum Brand {

    // MARK: - Action (the only saturated colour; pressable things only)

    /// Fills: buttons, the Sync pill, selected tab, toggles.
    static let primary = dynamic(light: 0xE8552B, dark: 0xEF6236)
    /// Text-weight action colour (links, inline actions); darker in light mode for 4.5:1 on white.
    static let primaryText = dynamic(light: 0xC4421C, dark: 0xFF8A62)
    static let onPrimary = Color.white

    // MARK: - Ink

    static let label = dynamic(light: 0x2A2522, dark: 0xF3ECE6)
    static let secondaryLabel = dynamic(light: 0x6E625A, dark: 0xB3A69C)
    static let tertiaryLabel = dynamic(light: 0x8F837A, dark: 0x8A7E75)
    static let placeholder = dynamic(light: 0x7D7169, dark: 0x948880)

    // MARK: - Surfaces

    /// Warm tinted page ground.
    static let pageBackground = dynamic(light: 0xF6F1EB, dark: 0x1A1613)
    /// Cards sitting on the ground.
    static let cardBackground = dynamic(light: 0xFFFFFF, dark: 0x27211D)
    /// Wells inside a card (metric-group tiles, icon tiles).
    static let inset = dynamic(light: 0xF6F1EB, dark: 0x332B26)
    static let fieldBackground = cardBackground
    static let separator = dynamic(light: 0xEDE5DC, dark: 0x3A322C)
    /// Disabled fills.
    static let fill = dynamic(light: 0xEDE5DC, dark: 0x3A322C)

    // MARK: - Status (inside cards only, never decoration)

    static let success = dynamic(light: 0x3F8F5E, dark: 0x6CC08A)
    static let successWell = dynamic(light: 0xE5F2EA, dark: 0x22382A)
    static let caution = dynamic(light: 0xB5581C, dark: 0xF0A56B)
    static let cautionWell = dynamic(light: 0xFBEDE3, dark: 0x3A2A1F)
    static let danger = Color(uiColor: .systemRed)
    static let health = dynamic(light: 0xE0314B, dark: 0xFF5C74)
    static let healthWell = dynamic(light: 0xFDE7EA, dark: 0x3D2228)

    // MARK: - Shape

    static let cardRadius: CGFloat = 24
    static let tileRadius: CGFloat = 16
    static let fieldRadius: CGFloat = 16

    // MARK: - Type (rounded for titles and numbers, SF Pro for body; all Dynamic Type)

    static func rounded(_ style: Font.TextStyle, _ weight: Font.Weight = .semibold) -> Font {
        .system(style, design: .rounded, weight: weight)
    }

    /// Navigation bar titles in the rounded face and warm ink; call once at launch.
    static func applyAppearance() {
        func roundedFont(_ style: UIFont.TextStyle, _ weight: UIFont.Weight) -> UIFont {
            let base = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: style).pointSize, weight: weight)
            let font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 0) } ?? base
            return UIFontMetrics(forTextStyle: style).scaledFont(for: font)
        }
        let ink = UIColor(label)
        // Bars blur over the warm ground instead of the system's cool grey.
        let ground = UIColor(pageBackground)
        let warmBar = UIColor { ground.resolvedColor(with: $0).withAlphaComponent(0.92) }

        let nav = UINavigationBarAppearance()
        nav.configureWithDefaultBackground()
        nav.backgroundColor = warmBar
        nav.largeTitleTextAttributes = [.font: roundedFont(.largeTitle, .bold), .foregroundColor: ink]
        nav.titleTextAttributes = [.font: roundedFont(.headline, .semibold), .foregroundColor: ink]
        let navEdge = nav.copy()
        navEdge.configureWithTransparentBackground()
        navEdge.largeTitleTextAttributes = nav.largeTitleTextAttributes
        navEdge.titleTextAttributes = nav.titleTextAttributes
        UINavigationBar.appearance().standardAppearance = nav
        UINavigationBar.appearance().compactAppearance = nav
        UINavigationBar.appearance().scrollEdgeAppearance = navEdge

        let tab = UITabBarAppearance()
        tab.configureWithDefaultBackground()
        tab.backgroundColor = warmBar
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab
    }

    // MARK: - Helpers

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        func ui(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
    }
}

// MARK: - Press feedback (the world's one motion: a soft spring, none under Reduce Motion)

private struct PressScale: ViewModifier {
    var pressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
            .opacity(pressed && reduceMotion ? 0.85 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: pressed)
    }
}

/// Tappable cards and tiles: no chrome change, just the spring.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(PressScale(pressed: configuration.isPressed))
    }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Brand.rounded(.headline, .bold))
            .foregroundStyle(enabled ? Brand.onPrimary : Brand.tertiaryLabel)
            .frame(maxWidth: .infinity, minHeight: 54)
            .padding(.horizontal, 16)
            .background(enabled ? Brand.primary : Brand.fill, in: Capsule())
            .shadow(color: enabled ? Brand.primary.opacity(0.28) : .clear, radius: 12, y: 6)
            .modifier(PressScale(pressed: configuration.isPressed && enabled))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Brand.rounded(.headline))
            .foregroundStyle(enabled ? Brand.label : Brand.tertiaryLabel)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 16)
            .background(Brand.cardBackground, in: Capsule())
            .overlay(Capsule().strokeBorder(Brand.separator, lineWidth: 1))
            .modifier(PressScale(pressed: configuration.isPressed && enabled))
    }
}

// MARK: - Card

extension View {
    /// White card on the warm ground: 24pt continuous corners, soft two-layer shadow.
    func brandCard(padding: CGFloat = 18, fill: Color = Brand.cardBackground) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Shadow sits on the shape only, so text and inner tiles don't inherit it.
            .background(
                RoundedRectangle(cornerRadius: Brand.cardRadius, style: .continuous)
                    .fill(fill)
                    .shadow(color: Color.black.opacity(0.04), radius: 1, y: 1)
                    .shadow(color: Color.black.opacity(0.05), radius: 12, y: 6)
            )
    }

    /// Rounded icon well used by cards and rows; grows with Dynamic Type so the symbol stays inside.
    func iconWell(_ well: Color, size: CGFloat = 36) -> some View {
        modifier(IconWell(well: well, base: size))
    }
}

private struct IconWell: ViewModifier {
    var well: Color
    var base: CGFloat
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    func body(content: Content) -> some View {
        let size = base * scale
        content
            .font(.body.weight(.semibold))
            .frame(width: size, height: size)
            .background(well, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - Floating primary action (shared by Home and Sync)

/// A full-width pill floating on the ground above the tab bar; content fades under it.
struct StickyPrimaryBar<Label: View, Footer: View>: View {
    var primaryEnabled: Bool = true
    var primaryAction: () -> Void
    @ViewBuilder var label: () -> Label
    @ViewBuilder var footer: () -> Footer

    init(
        primaryEnabled: Bool = true,
        primaryAction: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> Label,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.primaryEnabled = primaryEnabled
        self.primaryAction = primaryAction
        self.label = label
        self.footer = footer
    }

    var body: some View {
        VStack(spacing: 10) {
            Button(action: primaryAction) { label() }
                .buttonStyle(PrimaryButtonStyle(enabled: primaryEnabled))
                .disabled(!primaryEnabled)
            footer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
        .padding(.bottom, 10)
        .background(
            LinearGradient(stops: [.init(color: Brand.pageBackground.opacity(0), location: 0),
                                   .init(color: Brand.pageBackground, location: 0.35)],
                           startPoint: .top, endPoint: .bottom)
        )
    }
}

extension StickyPrimaryBar where Footer == EmptyView {
    init(
        primaryEnabled: Bool = true,
        primaryAction: @escaping () -> Void,
        @ViewBuilder label: @escaping () -> Label
    ) {
        self.init(primaryEnabled: primaryEnabled, primaryAction: primaryAction, label: label, footer: { EmptyView() })
    }
}

/// Shared “Syncing…” primary label.
struct SyncingPrimaryLabel: View {
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().tint(Brand.onPrimary)
            Text(L10n.homeSyncing)
        }
    }
}
