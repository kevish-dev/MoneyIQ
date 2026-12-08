import SwiftUI

enum SplitDesign {
    static let ink = AppTheme.ink
    static let muted = AppTheme.muted
    static let paper = AppTheme.pageGradient

    static func money(_ amount: Decimal, code: String) -> String {
        amount.formatted(.currency(code: code).precision(.fractionLength(0...2)))
    }

    static func balanceDescription(_ net: Decimal, name: String) -> String {
        if net > 0 { return "\(name) owes you" }
        if net < 0 { return "You owe \(name)" }
        return "All settled up"
    }
}

struct SplitAvatar: View {
    let name: String
    var size: CGFloat = 48

    private var initials: String {
        String(name.split(separator: " ").prefix(2).compactMap(\.first)).uppercased()
    }

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
            .fill(.primary.opacity(0.07))
            .frame(width: size, height: size)
            .overlay {
                Text(initials.isEmpty ? "?" : initials)
                    .font(.system(size: size * 0.33, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
            }
            .accessibilityHidden(true)
    }
}
