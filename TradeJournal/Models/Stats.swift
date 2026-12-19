import Foundation

// MARK: - /stats (PascalCase payload)
//
// Unlike every other endpoint, `/stats` serialises Go structs without json
// tags, so the keys are PascalCase. Each type below lists those keys verbatim
// in its CodingKeys so the contract is auditable field by field.
//
// `AvgR` is the SYSTEM R (derived from fills) and is nullable: nil means "no
// review in this group has an R", which renders as "—" and is excluded from
// averages rather than counted as 0R.

struct StrategyStat: Decodable, Identifiable {
    var strategyID: Int
    var strategyName: String
    var kind: String
    var plans: Int
    var reviewed: Int
    var open: Int
    var wins: Int
    var losses: Int
    var breakeven: Int
    var winRate: Double
    var avgR: Double?
    var sumPnL: Double
    var grossWin: Double
    var grossLoss: Double
    var profitFactor: Double
    var hasProfitFactor: Bool

    var id: Int { return strategyID }
    var kindLabel: String { return StrategyKind.label(for: kind) }
    var hasData: Bool { return reviewed > 0 || open > 0 }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.strategyID = c.tjValue(Int.self, .strategyID, 0)
        self.strategyName = c.tjValue(String.self, .strategyName, "")
        self.kind = c.tjValue(String.self, .kind, "")
        self.plans = c.tjValue(Int.self, .plans, 0)
        self.reviewed = c.tjValue(Int.self, .reviewed, 0)
        self.open = c.tjValue(Int.self, .open, 0)
        self.wins = c.tjValue(Int.self, .wins, 0)
        self.losses = c.tjValue(Int.self, .losses, 0)
        self.breakeven = c.tjValue(Int.self, .breakeven, 0)
        self.winRate = c.tjValue(Double.self, .winRate, 0)
        self.avgR = c.tjOptional(Double.self, .avgR)
        self.sumPnL = c.tjValue(Double.self, .sumPnL, 0)
        self.grossWin = c.tjValue(Double.self, .grossWin, 0)
        self.grossLoss = c.tjValue(Double.self, .grossLoss, 0)
        self.profitFactor = c.tjValue(Double.self, .profitFactor, 0)
        self.hasProfitFactor = c.tjValue(Bool.self, .hasProfitFactor, false)
    }

    private enum CodingKeys: String, CodingKey {
        case strategyID = "StrategyID"
        case strategyName = "StrategyName"
        case kind = "Kind"
        case plans = "Plans"
        case reviewed = "Reviewed"
        case open = "Open"
        case wins = "Wins"
        case losses = "Losses"
        case breakeven = "Breakeven"
        case winRate = "WinRate"
        case avgR = "AvgR"
        case sumPnL = "SumPnL"
        case grossWin = "GrossWin"
        case grossLoss = "GrossLoss"
        case profitFactor = "ProfitFactor"
        case hasProfitFactor = "HasProfitFactor"
    }
}

struct FollowStat: Decodable, Identifiable {
    /// "yes" | "no" | "unknown"
    var group: String
    var reviewed: Int
    var open: Int
    var wins: Int
    var winRate: Double
    var avgR: Double?

    var id: String { return group }

    var label: String {
        switch group {
        case "yes": return "按计划"
        case "no": return "没按计划"
        case "unknown": return "未记录"
        default: return group
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.group = c.tjValue(String.self, .group, "unknown")
        self.reviewed = c.tjValue(Int.self, .reviewed, 0)
        self.open = c.tjValue(Int.self, .open, 0)
        self.wins = c.tjValue(Int.self, .wins, 0)
        self.winRate = c.tjValue(Double.self, .winRate, 0)
        self.avgR = c.tjOptional(Double.self, .avgR)
    }

    private enum CodingKeys: String, CodingKey {
        case group = "Group"
        case reviewed = "Reviewed"
        case open = "Open"
        case wins = "Wins"
        case winRate = "WinRate"
        case avgR = "AvgR"
    }
}

struct TagCount: Decodable, Identifiable {
    var tag: String
    var count: Int

    var id: String { return tag }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.tag = c.tjValue(String.self, .tag, "")
        self.count = c.tjValue(Int.self, .count, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case tag = "Tag"
        case count = "Count"
    }
}

struct MonthStat: Decodable, Identifiable {
    /// "YYYY-MM"
    var month: String
    var reviewed: Int
    var wins: Int
    var winRate: Double
    var sumPnL: Double
    var avgR: Double?

    var id: String { return month }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.month = c.tjValue(String.self, .month, "")
        self.reviewed = c.tjValue(Int.self, .reviewed, 0)
        self.wins = c.tjValue(Int.self, .wins, 0)
        self.winRate = c.tjValue(Double.self, .winRate, 0)
        self.sumPnL = c.tjValue(Double.self, .sumPnL, 0)
        self.avgR = c.tjOptional(Double.self, .avgR)
    }

    private enum CodingKeys: String, CodingKey {
        case month = "Month"
        case reviewed = "Reviewed"
        case wins = "Wins"
        case winRate = "WinRate"
        case sumPnL = "SumPnL"
        case avgR = "AvgR"
    }
}

struct SymbolStat: Decodable, Identifiable {
    var symbol: String
    var name: String
    var reviewed: Int
    var wins: Int
    var winRate: Double
    var sumPnL: Double

    var id: String { return symbol }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.symbol = c.tjValue(String.self, .symbol, "")
        self.name = c.tjValue(String.self, .name, "")
        self.reviewed = c.tjValue(Int.self, .reviewed, 0)
        self.wins = c.tjValue(Int.self, .wins, 0)
        self.winRate = c.tjValue(Double.self, .winRate, 0)
        self.sumPnL = c.tjValue(Double.self, .sumPnL, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case symbol = "Symbol"
        case name = "Name"
        case reviewed = "Reviewed"
        case wins = "Wins"
        case winRate = "WinRate"
        case sumPnL = "SumPnL"
    }
}

struct Stats: Decodable {
    var strategies: [StrategyStat]
    var follow: [FollowStat]
    var topTags: [TagCount]
    var months: [MonthStat]
    var symbols: [SymbolStat]
    var totalPlans: Int
    var totalTrades: Int
    var totalReview: Int
    var totalOpen: Int
    var overallWin: Double
    var overallAvgR: Double?

    static let empty = Stats(strategies: [], follow: [], topTags: [], months: [],
                             symbols: [], totalPlans: 0, totalTrades: 0,
                             totalReview: 0, totalOpen: 0, overallWin: 0, overallAvgR: nil)

    init(strategies: [StrategyStat], follow: [FollowStat], topTags: [TagCount],
         months: [MonthStat], symbols: [SymbolStat], totalPlans: Int,
         totalTrades: Int, totalReview: Int, totalOpen: Int,
         overallWin: Double, overallAvgR: Double?) {
        self.strategies = strategies
        self.follow = follow
        self.topTags = topTags
        self.months = months
        self.symbols = symbols
        self.totalPlans = totalPlans
        self.totalTrades = totalTrades
        self.totalReview = totalReview
        self.totalOpen = totalOpen
        self.overallWin = overallWin
        self.overallAvgR = overallAvgR
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.strategies = c.tjValue([StrategyStat].self, .strategies, [])
        self.follow = c.tjValue([FollowStat].self, .follow, [])
        self.topTags = c.tjValue([TagCount].self, .topTags, [])
        self.months = c.tjValue([MonthStat].self, .months, [])
        self.symbols = c.tjValue([SymbolStat].self, .symbols, [])
        self.totalPlans = c.tjValue(Int.self, .totalPlans, 0)
        self.totalTrades = c.tjValue(Int.self, .totalTrades, 0)
        self.totalReview = c.tjValue(Int.self, .totalReview, 0)
        self.totalOpen = c.tjValue(Int.self, .totalOpen, 0)
        self.overallWin = c.tjValue(Double.self, .overallWin, 0)
        self.overallAvgR = c.tjOptional(Double.self, .overallAvgR)
    }

    private enum CodingKeys: String, CodingKey {
        case strategies = "Strategies"
        case follow = "Follow"
        case topTags = "TopTags"
        case months = "Months"
        case symbols = "Symbols"
        case totalPlans = "TotalPlans"
        case totalTrades = "TotalTrades"
        case totalReview = "TotalReview"
        case totalOpen = "TotalOpen"
        case overallWin = "OverallWin"
        case overallAvgR = "OverallAvgR"
    }
}
