import Foundation
import SwiftData

enum DefaultDataSeeder {
    struct Seed {
        let name: String
        let kind: CategoryKind
        let icon: String
        let color: String
        let subs: [String]
    }

    static let seeds: [Seed] = [
        Seed(name: "Food & Dining", kind: .expense, icon: "fork.knife", color: "#FF9500", subs: ["Groceries", "Restaurants", "Coffee"]),
        Seed(name: "Transport", kind: .expense, icon: "car.fill", color: "#0A84FF", subs: ["Fuel", "Public Transit", "Taxi"]),
        Seed(name: "Housing", kind: .expense, icon: "house.fill", color: "#5E5CE6", subs: ["Rent", "Utilities", "Maintenance"]),
        Seed(name: "Shopping", kind: .expense, icon: "bag.fill", color: "#FF2D55", subs: []),
        Seed(name: "Health", kind: .expense, icon: "cross.case.fill", color: "#FF3B30", subs: []),
        Seed(name: "Entertainment", kind: .expense, icon: "film.fill", color: "#BF5AF2", subs: []),
        Seed(name: "Education", kind: .expense, icon: "book.fill", color: "#64D2FF", subs: []),
        Seed(name: "Travel", kind: .expense, icon: "airplane", color: "#30B0C7", subs: []),
        Seed(name: "Bills", kind: .expense, icon: "doc.text.fill", color: "#A2845E", subs: []),
        Seed(name: "Personal Care", kind: .expense, icon: "sparkles", color: "#FF6482", subs: []),
        Seed(name: "Gifts & Donations", kind: .expense, icon: "gift.fill", color: "#FFD60A", subs: []),
        Seed(name: "Other", kind: .expense, icon: "ellipsis.circle.fill", color: "#8E8E93", subs: []),
        Seed(name: "Salary", kind: .income, icon: "banknote.fill", color: "#34C759", subs: []),
        Seed(name: "Freelance", kind: .income, icon: "briefcase.fill", color: "#30D158", subs: []),
        Seed(name: "Investments", kind: .income, icon: "chart.line.uptrend.xyaxis", color: "#32ADE6", subs: []),
        Seed(name: "Gifts Received", kind: .income, icon: "gift.fill", color: "#FFD60A", subs: []),
        Seed(name: "Other Income", kind: .income, icon: "plus.circle.fill", color: "#8E8E93", subs: [])
    ]

    /// Idempotent: runs once, guarded by `FinancialSettings.defaultsSeeded`.
    @discardableResult
    static func seedIfNeeded(context: ModelContext, settings: FinancialSettings) throws -> Bool {
        guard !settings.defaultsSeeded else { return false }
        for (index, seed) in seeds.enumerated() {
            let category = Category(name: seed.name, kind: seed.kind, iconName: seed.icon,
                                    colorHex: seed.color, sortOrder: index)
            context.insert(category)
            for (i, name) in seed.subs.enumerated() {
                let sub = Subcategory(name: name, sortOrder: i)
                context.insert(sub)
                sub.category = category
            }
        }
        settings.defaultsSeeded = true
        try context.save()
        return true
    }
}
