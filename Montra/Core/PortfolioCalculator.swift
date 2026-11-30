import Foundation

struct HoldingInput: Equatable {
    let name: String
    let type: AssetType
    let currentValue: Decimal
    let cost: Decimal
}

struct Holding: Equatable, Identifiable {
    let name: String
    let type: AssetType
    let currentValue: Decimal
    let cost: Decimal
    let gain: Decimal
    /// gain / cost; nil when cost is unknown (0).
    let returnFraction: Decimal?
    /// share of the portfolio's current value (0...1).
    let weight: Decimal
    var id: String { name }
}

struct PortfolioSummary: Equatable {
    let holdings: [Holding]
    let totalValue: Decimal
    let totalCost: Decimal
    var gain: Decimal { totalValue - totalCost }
    /// Return on holdings with a known cost basis only.
    let returnFraction: Decimal?
}

enum PortfolioCalculator {
    static func summary(_ inputs: [HoldingInput]) -> PortfolioSummary {
        let total = inputs.reduce(Decimal(0)) { $0 + $1.currentValue }
        let holdings = inputs.map { i in
            Holding(name: i.name, type: i.type, currentValue: i.currentValue, cost: i.cost, gain: i.currentValue - i.cost,
                    returnFraction: i.cost > 0 ? Money.rounded((i.currentValue - i.cost) / i.cost, scale: 4) : nil,
                    weight: total > 0 ? Money.rounded(i.currentValue / total, scale: 4) : 0)
        }.sorted { $0.currentValue != $1.currentValue ? $0.currentValue > $1.currentValue : $0.name < $1.name }
        let known = inputs.filter { $0.cost > 0 }
        let knownCost = known.reduce(Decimal(0)) { $0 + $1.cost }
        let knownValue = known.reduce(Decimal(0)) { $0 + $1.currentValue }
        return PortfolioSummary(holdings: holdings, totalValue: total, totalCost: inputs.reduce(0) { $0 + $1.cost },
                                returnFraction: knownCost > 0 ? Money.rounded((knownValue - knownCost) / knownCost, scale: 4) : nil)
    }

    static func allocationByType(_ inputs: [HoldingInput]) -> [(type: AssetType, value: Decimal, weight: Decimal)] {
        let total = inputs.reduce(Decimal(0)) { $0 + $1.currentValue }
        var sums: [AssetType: Decimal] = [:]
        for i in inputs { sums[i.type, default: 0] += i.currentValue }
        return sums.map { (type: $0.key, value: $0.value, weight: total > 0 ? Money.rounded($0.value / total, scale: 4) : 0) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.type.rawValue < $1.type.rawValue }
    }
}
