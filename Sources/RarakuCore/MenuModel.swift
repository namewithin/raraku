import Foundation

/// One line of the provider view: a category with its tokens and dollars.
public struct MenuRow {
    public var category: Category
    public var tokens: Int
    public var usd: Double
    /// dollars as percent of the provider's cost in the window
    public var pctCost: Double

    public var key: String { category.rawValue }
    public var label: String { category.label }
    public var hint: String { category.hint }
}

/// What the menu shows for one provider in one window: category rows, totals, unpriced tokens.
public struct ProviderMenu {
    public var wasteRows: [MenuRow]
    public var infoRows: [MenuRow]
    public var wasteTotal: Int
    public var inputTotal: Int
    public var usdWaste: Double
    public var usdTotal: Double
    /// wasted dollars as percent of cost (0 when there is no cost)
    public var pctCost: Double
    public var unpricedTokens: Int
}

/// One row of the top-sessions table.
public struct SessionRow {
    public var id: String
    public var project: String
    public var last: Int
    public var wasteTokens: Int
    public var usdWaste: Double
    public var usdTotal: Double
    public var pct: Double
    public var cause: Category

    public var causeLabel: String { cause.causeLabel }
    public var hint: String { cause.hint }
    /// Last folder of the project path; the short id when there is no path.
    public var name: String {
        let base = (project as NSString).lastPathComponent
        return base.isEmpty ? (project.isEmpty ? String(id.prefix(8)) : project) : base
    }
    public var date: String { MenuModel.dayString(Double(last)) }
    /// The one-line text of the row in the menu.
    public var text: String {
        "\(name)  \(date)  \(MenuModel.usd(usdWaste)) of \(MenuModel.usd(usdTotal)) (\(String(format: "%.1f", pct))%)  \(causeLabel)"
    }
}

/// One coloured segment of one day's bar in the 30-day chart.
public struct ChartPoint {
    public var date: String
    public var category: Category
    public var usd: Double
}

/// Everything the menu window shows. The view reads only this.
public struct MenuModel {
    public var windows: [String: [Provider: ProviderMenu]]
    public var topSessions: [String: [Provider: [SessionRow]]]
    /// provider -> 30 days x 5 waste categories, oldest day first
    public var chart: [Provider: [ChartPoint]]
    public var days: [String]
    public var todayWasteUsd: Double
    /// Models that had no price, as "provider:model"
    public var unpricedModels: [String]
    /// Date of the price list, e.g. "2026-12-22"
    public var pricesAsOf: String
    public var priceNote: String { Self.priceNote }

    public static let priceNote = "API list prices, not your subscription bill"

    /// Builds the menu content from an analysis result.
    public init(_ r: AnalysisResult) {
        func row(_ t: Totals, _ c: Category) -> MenuRow {
            let usd = t.dollars(c)
            return MenuRow(category: c, tokens: t[c], usd: usd, pctCost: t.usdTotal > 0 ? 100 * usd / t.usdTotal : 0)
        }
        var w: [String: [Provider: ProviderMenu]] = [:]
        var top: [String: [Provider: [SessionRow]]] = [:]
        for win in windowKeys {
            var per: [Provider: ProviderMenu] = [:]
            var rows: [Provider: [SessionRow]] = [:]
            for p in Provider.allCases {
                let t = r.totals(win, p)
                let waste = Category.waste.map { row(t, $0) }
                per[p] = ProviderMenu(wasteRows: waste, infoRows: Category.allCases.filter { !$0.isWaste }.map { row(t, $0) },
                                      wasteTotal: waste.reduce(0) { $0 + $1.tokens }, inputTotal: t.inputTotal,
                                      usdWaste: t.usdWaste, usdTotal: t.usdTotal,
                                      pctCost: t.usdTotal > 0 ? 100 * t.usdWaste / t.usdTotal : 0, unpricedTokens: t.unpricedTokens)
                rows[p] = (r.topUsd[win]?[p] ?? []).map {
                    SessionRow(id: $0.id, project: $0.project, last: $0.last, wasteTokens: $0.wasteTokens, usdWaste: $0.usdWaste,
                               usdTotal: $0.usdTotal, pct: $0.usdTotal > 0 ? 100 * $0.usdWaste / $0.usdTotal : 0, cause: $0.cause)
                }
            }
            w[win] = per
            top[win] = rows
        }
        windows = w
        topSessions = top
        days = Self.chartDays(now: r.now, calendar: .current)
        var ch: [Provider: [ChartPoint]] = [:]
        for p in Provider.allCases {
            ch[p] = days.flatMap { d in Category.waste.map { ChartPoint(date: d, category: $0, usd: r.daily(d, p)[$0]) } }
        }
        chart = ch
        todayWasteUsd = Provider.allCases.reduce(0) { $0 + (w["today"]?[$1]?.usdWaste ?? 0) }
        unpricedModels = r.unpricedModels
        pricesAsOf = r.pricesAsOf
    }

    /// The 30 local dates ending with the day of `now`, oldest first, stepping whole calendar days
    /// (so a daylight-saving change cannot repeat or skip a date).
    public static func chartDays(now: Double, calendar: Calendar) -> [String] {
        let today = calendar.startOfDay(for: Date(timeIntervalSince1970: now))
        // keys are always Gregorian, whatever calendar the Mac is set to
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return (0..<30).reversed().map { i in
            let d = calendar.date(byAdding: .day, value: -i, to: today) ?? today
            let c = gregorian.dateComponents([.year, .month, .day], from: d)
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }
    }

    /// Local date of a time stamp as YYYY-MM-DD.
    public static func dayString(_ t: Double) -> String {
        var tt = time_t(t.rounded(.down)); var lt = tm(); localtime_r(&tt, &lt)
        return String(format: "%04d-%02d-%02d", Int(lt.tm_year) + 1900, Int(lt.tm_mon) + 1, Int(lt.tm_mday))
    }

    /// 1234.5 -> "$1,234.50"
    public static func usd(_ x: Double) -> String {
        let s = String(format: "%.2f", x)
        let parts = s.split(separator: ".")
        var whole = Array(parts[0]); var neg = false
        if whole.first == "-" { neg = true; whole.removeFirst() }
        var out = ""
        for (i, c) in whole.enumerated() {
            if i > 0 && (whole.count - i) % 3 == 0 { out.append(",") }
            out.append(c)
        }
        return (neg ? "-$" : "$") + out + "." + parts[1]
    }

    /// Text of the menu bar item.
    public var title: String { Self.usd(todayWasteUsd) }

    /// 1234567 -> "1.2M"
    public static func short(_ n: Int) -> String {
        if n >= 999_500_000 { return String(format: "%.1fB", Double(n) / 1e9) }
        if n >= 999_500 { return String(format: "%.1fM", Double(n) / 1e6) }
        if n >= 1000 { return String(format: "%.0fK", Double(n) / 1e3) }
        return "\(n)"
    }
}

/// Writes the analyzer JSON to `path` (the app's snapshot file), creating folders as needed.
public func writeSnapshot(_ json: [String: Any], to path: String) throws {
    let data = try jsonData(json)
    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: .atomic)
}
