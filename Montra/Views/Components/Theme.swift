import SwiftUI

extension Color {
    init(hex: String) {
        var h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        var value: UInt64 = 0
        Scanner(string: h).scanHexInt64(&value)
        self.init(.sRGB,
                  red: Double((value >> 16) & 0xFF) / 255,
                  green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255,
                  opacity: 1)
    }
}

enum Theme {
    static let palette = ["#0A84FF", "#5E5CE6", "#BF5AF2", "#FF2D55", "#FF3B30", "#FF9500",
                          "#FFD60A", "#34C759", "#30B0C7", "#64D2FF", "#A2845E", "#8E8E93"]
    static let icons = ["tag.fill", "fork.knife", "cart.fill", "car.fill", "house.fill", "bag.fill",
                        "cross.case.fill", "film.fill", "book.fill", "airplane", "doc.text.fill",
                        "gift.fill", "banknote.fill", "briefcase.fill", "heart.fill", "pawprint.fill",
                        "gamecontroller.fill", "figure.run", "wifi", "bolt.fill"]

    static func statusColor(_ status: BudgetStatus) -> Color {
        switch status {
        case .onTrack: return .green
        case .warning: return .orange
        case .exceeded: return .red
        }
    }
    static func amountColor(_ kind: TransactionKind) -> Color {
        switch kind {
        case .income: return .green
        case .expense: return .primary
        case .transfer: return .blue
        }
    }
}

struct IconBadge: View {
    let systemName: String
    let colorHex: String
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 36

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color(hex: colorHex), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct MoneyText: View {
    let amount: Decimal
    let currencyCode: String
    var body: some View {
        Text(Money.format(amount, currencyCode: currencyCode))
            .monospacedDigit()
    }
}

struct SwatchPicker: View {
    @Binding var selection: String
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 12) {
            ForEach(Theme.palette, id: \.self) { hex in
                Button { selection = hex } label: {
                    Circle().fill(Color(hex: hex))
                        .frame(width: 32, height: 32)
                        .overlay(Circle().strokeBorder(.primary, lineWidth: selection == hex ? 3 : 0))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Color \(hex)")
                .accessibilityAddTraits(selection == hex ? .isSelected : [])
            }
        }
    }
}

struct IconPicker: View {
    @Binding var selection: String
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44))], spacing: 8) {
            ForEach(Theme.icons, id: \.self) { name in
                Button { selection = name } label: {
                    Image(systemName: name)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(selection == name ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name.replacingOccurrences(of: ".fill", with: "").replacingOccurrences(of: ".", with: " "))
                .accessibilityAddTraits(selection == name ? .isSelected : [])
            }
        }
    }
}

struct BudgetBar: View {
    let progress: BudgetProgress
    var body: some View {
        ProgressView(value: progress.clampedFraction)
            .tint(Theme.statusColor(progress.status))
            .accessibilityHidden(true)
    }
}

struct ErrorAlert: ViewModifier {
    @Binding var message: String?
    func body(content: Content) -> some View {
        content.alert("Something went wrong", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }
}
extension View {
    func errorAlert(_ message: Binding<String?>) -> some View { modifier(ErrorAlert(message: message)) }
}
