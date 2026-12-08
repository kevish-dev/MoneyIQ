import SwiftUI

/// Adaptive palette and layout shared by MoneyIQ’s screens.
enum AppTheme {
    static let ink = Color.primary
    static let muted = Color.secondary
    static let pageGradient = LinearGradient(
        colors: [
            Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
                ? UIColor(white: 0.14, alpha: 1) : UIColor(white: 0.96, alpha: 1) }),
            Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
                ? UIColor(white: 0.055, alpha: 1) : UIColor(white: 0.99, alpha: 1) })
        ],
        startPoint: .top,
        endPoint: .bottom
    )

    static let trailingToolbarPlacement: ToolbarItemPlacement = .topBarTrailing

}

struct DashboardToolbar: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Text("MoneyIQ")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .fixedSize()
        }
        .sharedBackgroundVisibility(.hidden)
    }
}

struct DashboardHeading: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title)
            .font(.largeTitle.weight(.semibold))
            .tracking(-1)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Highlights the primary action in either appearance.
struct PrimaryGlassButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: controlSize == .large || controlSize == .extraLarge ? 52 : 44)
            .contentShape(.capsule)
            .glassEffect(.regular.tint(Color.primary.opacity(0.10)).interactive(isEnabled), in: .capsule)
            .opacity(isEnabled ? (configuration.isPressed ? 0.86 : 1) : 0.45)
    }
}

struct DashboardControlIcon: View {
    let symbol: String

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: 44, height: 44)
            .contentShape(.circle)
            .glassEffect(.regular.interactive(), in: .circle)
    }
}

struct DashboardEmptyState: View {
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(message).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func dashboardInsets() -> some View {
        frame(maxWidth: 640)
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
    }

    func summaryGlass() -> some View {
        padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 30))
    }

    func dashboardSectionTitle() -> some View {
        font(.title2.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
    }


    func compactFormLayout() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background(AppTheme.pageGradient.ignoresSafeArea())
            .listSectionSpacing(.compact)
            .navigationBarTitleDisplayMode(.inline)
    }
}
