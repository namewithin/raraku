import Foundation

/// Version printed by `raraku --version` and written into the JSON.
public let rarakuVersion = "0.1.0"

/// The four time windows, in menu order.
public let windowKeys = ["today", "7d", "30d", "all"]

func r6(_ x: Double) -> Double { (x * 1e6).rounded() / 1e6 }

/// Dollars per category plus the cost of everything.
public struct Money {
    var byCategory = [Double](repeating: 0, count: Category.count)
    var all = 0.0

    public subscript(c: Category) -> Double { byCategory[c.index] }
    public var total: Double { all }
    /// Sum over the waste categories.
    public var waste: Double { Category.waste.reduce(0) { $0 + byCategory[$1.index] } }

    /// JSON fields `usd_total`, `usd_waste` and `usd_<category>` (cold starts have no dollars).
    func json() -> [String: Any] {
        var o: [String: Any] = ["usd_total": r6(all), "usd_waste": r6(waste)]
        for c in Category.allCases where c != .coldStart { o["usd_" + c.rawValue] = r6(byCategory[c.index]) }
        return o
    }
}

/// Counters for one provider (and one window): tokens, misses, dollars, unpriced tokens.
public struct Totals {
    var tokens = [Int](repeating: 0, count: Category.count)
    var n = [Int](repeating: 0, count: Category.count)
    /// Input tokens of all requests.
    public internal(set) var inputTotal = 0
    public internal(set) var usd = Money()
    var unpriced = 0

    public subscript(c: Category) -> Int { tokens[c.index] }
    /// How many misses were found (only the miss categories are counted).
    public func count(_ c: Category) -> Int { n[c.index] }
    public var unpricedTokens: Int { unpriced }
    public var usdTotal: Double { usd.total }
    public var usdWaste: Double { usd.waste }
    /// Dollars lost (or spent, for info categories) in category `c`.
    public func dollars(_ c: Category) -> Double { usd[c] }

    func json(money: Bool) -> [String: Any] {
        var o: [String: Any] = ["input_total": inputTotal]
        for c in Category.allCases {
            o[c.rawValue] = tokens[c.index]
            if c.isMiss { o["n_" + c.rawValue] = n[c.index] }
        }
        if money {
            o["unpriced_tokens"] = unpriced
            o.merge(usd.json()) { a, _ in a }
        }
        return o
    }
}

/// One session in a token-ranked top list.
public struct TopEntry { public var id: String; public var tokens: Int }

/// One row of the "worst sessions" list, ranked by wasted dollars.
public struct SessionUsd {
    public var id: String
    public var project: String
    public var last: Int
    public var wasteTokens: Int
    public var usdWaste: Double
    public var usdTotal: Double
    public var cause: Category
}

/// What the scan saw, for the "is my data being read?" question.
public struct ScanStats {
    public var claudeFiles = 0, claudeSkipped = 0
    public var codexFiles = 0, codexSkipped = 0, codexLegacy = 0

    var json: [String: Any] {
        ["claude": ["files": claudeFiles, "lines_skipped": claudeSkipped],
         "codex": ["files": codexFiles, "lines_skipped": codexSkipped, "legacy_files": codexLegacy]]
    }
}

/// Everything one scan finds: totals per provider and window, top sessions, daily dollars, scan statistics.
public struct AnalysisResult {
    /// Whole-history totals (window "all").
    public var claude: Totals { totals("all", .claude) }
    public var codex: Totals { totals("all", .codex) }
    public var windows: [String: [Provider: Totals]] = [:]
    public var top: [Provider: [TopEntry]] = [.claude: [], .codex: []]
    /// window -> provider -> ten sessions with the most wasted dollars
    public var topUsd: [String: [Provider: [SessionUsd]]] = [:]
    /// "YYYY-MM-DD" -> provider -> dollars
    var daily: [String: [Provider: Money]] = [:]
    /// "provider:model" for every model that had no price
    public var unpricedModels: [String] = []
    /// seconds since 1970 the analysis was made for
    public var now: Double = 0
    public var scan = ScanStats()
    /// Date of the price list in use ("_as_of" of prices.json)
    public var pricesAsOf = ""

    /// Totals of one window and provider (empty when the window is unknown).
    public func totals(_ window: String, _ provider: Provider) -> Totals { windows[window]?[provider] ?? Totals() }

    /// Dollars for one local day and provider.
    public func daily(_ date: String, _ provider: Provider) -> Money { daily[date]?[provider] ?? Money() }

    /// Same shape as reference/analyze.py output, plus the fields the oracle does not have.
    public var json: [String: Any] {
        var o: [String: Any] = [:]
        for p in Provider.allCases { o[p.rawValue] = totals("all", p).json(money: false) }
        var w: [String: Any] = [:]
        for (k, v) in windows {
            var per: [String: Any] = [:]
            for p in Provider.allCases { per[p.rawValue] = (v[p] ?? Totals()).json(money: true) }
            w[k] = per
        }
        o["windows"] = w
        var tp: [String: Any] = [:]
        for p in Provider.allCases { tp[p.rawValue] = (top[p] ?? []).map { [$0.id, $0.tokens] as [Any] } }
        o["top_sessions"] = tp
        var tu: [String: Any] = [:]
        for (win, per) in topUsd {
            var rows: [String: Any] = [:]
            for p in Provider.allCases {
                rows[p.rawValue] = (per[p] ?? []).map {
                    ["id": $0.id, "project": $0.project, "last": $0.last, "waste_tokens": $0.wasteTokens,
                     "usd_waste": $0.usdWaste, "usd_total": $0.usdTotal, "cause": $0.cause.rawValue] as [String: Any]
                }
            }
            tu[win] = rows
        }
        o["top_sessions_usd"] = tu
        var d: [String: Any] = [:]
        for (date, per) in daily {
            var row: [String: Any] = [:]
            for (p, m) in per { row[p.rawValue] = m.json() }
            d[date] = row
        }
        o["daily"] = d
        o["unpriced_models"] = unpricedModels
        o["scan"] = scan.json
        o["version"] = rarakuVersion
        o["prices_as_of"] = pricesAsOf
        o["generated_at"] = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: now))
        return o
    }
}

/// The one JSON encoding used by the CLI and the app snapshot: sorted keys, so output is stable.
public func jsonData(_ object: Any) throws -> Data {
    try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
}

/// Where to read logs, where to keep the parse index, what time it is and which prices to use.
public struct AnalyzerConfig {
    public var claudeRoot: String
    public var codexRoots: [String]
    public var indexPath: String?
    public var now: Date
    public var prices: Prices
    /// Settings for one analysis run.
    public init(claudeRoot: String, codexRoots: [String], indexPath: String?, now: Date = Date(), prices: Prices = Prices()) {
        self.claudeRoot = claudeRoot; self.codexRoots = codexRoots; self.indexPath = indexPath; self.now = now; self.prices = prices
    }
    /// The home folder: the HOME variable, so a test can point the whole tool at another folder.
    public static var home: String { ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory() }
    /// `~/Library/Application Support/Raraku`: the snapshot and the optional price file live here.
    public static var supportDir: String { home + "/Library/Application Support/Raraku" }
    /// The parse index lives with the caches, so the command line tool never creates the support folder.
    public static var cacheDir: String { home + "/Library/Caches/Raraku" }

    /// Logs, index and prices from the usual places. An argument wins over its environment variable
    /// (RARAKU_CLAUDE_DIR, RARAKU_CODEX_DIR, RARAKU_PRICES), which wins over the default.
    public static func standard(claudeDir: String? = nil, codexDir: String? = nil, pricesPath: String? = nil) -> AnalyzerConfig {
        let h = home
        let env = ProcessInfo.processInfo.environment
        func pick(_ arg: String?, _ name: String) -> String? {
            if let arg, !arg.isEmpty { return arg }
            if let v = env[name], !v.isEmpty { return v }
            return nil
        }
        let codex = pick(codexDir, "RARAKU_CODEX_DIR").map { [$0] } ?? [h + "/.codex/sessions", h + "/.codex/archived_sessions"]
        return AnalyzerConfig(claudeRoot: pick(claudeDir, "RARAKU_CLAUDE_DIR") ?? h + "/.claude/projects",
                              codexRoots: codex, indexPath: cacheDir + "/index",
                              prices: Prices.load(home: h, override: pick(pricesPath, "RARAKU_PRICES")))
    }
}

private struct SessionCounter {
    var order: [String] = []
    var value: [String: Int] = [:]
    mutating func add(_ id: String, _ n: Int) {
        if value[id] == nil { order.append(id) }
        value[id, default: 0] += n
    }
    func top(_ k: Int) -> [TopEntry] {
        let ranked = order.enumerated().sorted { a, b in
            let x = value[a.element] ?? 0, y = value[b.element] ?? 0
            return x != y ? x > y : a.offset < b.offset
        }
        return ranked.prefix(k).map { TopEntry(id: $0.element, tokens: value[$0.element] ?? 0) }
    }
}

/// What one session (one id, maybe from several files) did, for the dollar ranking.
private struct SessInfo {
    var usd = Money()
    var tok = [Int](repeating: 0, count: Category.count)
    var last = 0.0
    var cwd = ""
}

/// Local calendar day of a time stamp as yyyymmdd. Remembers the last day's bounds, because chains run in time order.
private struct DayCache {
    var lo = 0.0, hi = 0.0, day = 0
    mutating func key(_ t: Double) -> Int {
        if t >= lo && t < hi { return day }
        var tt = time_t(t.rounded(.down)); var lt = tm(); localtime_r(&tt, &lt)
        day = Int(lt.tm_year + 1900) * 10000 + Int(lt.tm_mon + 1) * 100 + Int(lt.tm_mday)
        lt.tm_hour = 0; lt.tm_min = 0; lt.tm_sec = 0; lt.tm_isdst = -1
        lo = Double(mktime(&lt))
        lt.tm_mday += 1; lt.tm_isdst = -1
        hi = Double(mktime(&lt))
        return day
    }
}

/// Everything the classifier adds up, for all time and for every window.
private struct Acc {
    var win: [[Totals]]
    var sess = [SessionCounter(), SessionCounter()]
    var info: [[String: SessInfo]] = [[:], [:]]
    var daily: [[Int: Money]] = [[:], [:]]
    var day = DayCache()
    let since: [Double]

    init(since: [Double]) { self.since = since; win = Array(repeating: [Totals(), Totals()], count: since.count) }

    /// Tokens (and dollars, when priced) of one kind at time `t`. `counted` adds one to the miss count.
    mutating func add(_ p: Provider, _ c: Category, _ n: Int, _ usd: Double?, _ t: Double, _ session: String, counted: Bool) {
        let i = p.index, k = c.index
        func put(_ x: inout Totals) {
            x.tokens[k] += n
            if counted { x.n[k] += 1 }
            if let usd { x.usd.byCategory[k] += usd }
        }
        for w in 0..<since.count where t >= since[w] { put(&win[w][i]) }
        if let usd { daily[i][day.key(t), default: Money()].byCategory[k] += usd }
        if c.isWaste { sess[i].add(session, n) }
    }

    /// The request itself: its input tokens and its cost (nil = unpriced model, `unpriced` tokens go unpriced).
    mutating func addRequest(_ p: Provider, _ tokens: Int, _ usd: Double?, _ unpriced: Int, _ t: Double) {
        let i = p.index
        func put(_ x: inout Totals) {
            x.inputTotal += tokens
            if let usd { x.usd.all += usd } else { x.unpriced += unpriced }
        }
        for w in 0..<since.count where t >= since[w] { put(&win[w][i]) }
        if let usd { daily[i][day.key(t), default: Money()].all += usd }
    }
}

// Rule constants. Each one is a judgement call; METHOD.md explains them.
/// Drops smaller than this are Codex lag noise, not cache misses.
private let minLoss: Int64 = 2048
/// A prompt below this share of the cache the previous request could read was cut on purpose (compaction).
private let compactionShrink = 0.8
/// Claude cache lifetime: 5 minutes by default, 1 hour when the request's 1-hour writes are at least its 5-minute writes.
private let claudeTTL5m = 300.0, claudeTTL1h = 3600.0
/// Codex logs do not say; misses are rare below 30 minutes of idle time in real logs.
private let codexTTL = 1800.0

/// Names and prices of the models and folders that requests point to.
private struct Tables {
    var models: [String] = []
    var cwds: [String] = []
    var price: [[ModelPrice?]] = [[], []]
    var unpriced: [Set<Int32>] = [[], []]
}

private func splitWrite(_ r: Req) -> (w5: Int64, w1: Int64) {
    let w1 = min(r.w1h, r.write)
    return (r.write - w1, w1)
}

/// Price per token of what this request did not read from cache.
private func nonreadRate(_ rt: Rates, _ r: Req, codex: Bool) -> Double {
    if codex { return rt.inn }
    let (w5, w1) = splitWrite(r)
    let n = r.fresh + w5 + w1
    return n > 0 ? (Double(r.fresh) * rt.inn + Double(w5) * rt.cw5 + Double(w1) * rt.cw1) / Double(n) : rt.inn
}

private func writeRate(_ rt: Rates, _ r: Req) -> Double {
    let (w5, w1) = splitWrite(r)
    return r.write > 0 ? (Double(w5) * rt.cw5 + Double(w1) * rt.cw1) / Double(r.write) : rt.inn
}

private func requestUsd(_ rt: Rates, _ r: Req, codex: Bool) -> Double {
    if codex { return Double(r.total - r.read) * rt.inn + Double(r.read) * rt.cr + Double(r.out) * rt.out }
    let (w5, w1) = splitWrite(r)
    return Double(r.fresh) * rt.inn + Double(r.read) * rt.cr + Double(w5) * rt.cw5 + Double(w1) * rt.cw1 + Double(r.out) * rt.out
}

/// How many tokens the previous request left in cache for this one to read.
private func expectedCache(_ prev: Req, codex: Bool) -> Int64 {
    codex ? prev.total : prev.read + prev.write
}

/// Cache lifetime after seeing request `r`: it only changes when the request wrote to cache.
private func nextTTL(_ ttl: Double, _ r: Req) -> Double {
    if r.w1h + r.w5m > 0 { return r.w1h >= r.w5m ? claudeTTL1h : claudeTTL5m }
    return r.write > 0 ? claudeTTL5m : ttl
}

/// The reason for a miss, first match wins. `compacts` are the times of automatic compactions.
private func decideCategory(prev: Req, _ r: Req, expected: Int64, ttl: Double, compacts: [Double]) -> Category {
    if r.model != prev.model { return .modelSwitch }
    if Double(r.total) < compactionShrink * Double(expected) { return .compaction }
    // an auto-compact between the two requests that left the prompt at 80%+ of its size
    if compacts.contains(where: { prev.t < $0 && $0 <= r.t }) { return .compactLoop }
    return r.t - prev.t > ttl ? .expired : .invalidated
}

private func classify(_ chain: [Req], _ provider: Provider, _ acc: inout Acc, _ tb: inout Tables, _ session: String, _ compacts: [Double]) {
    guard !chain.isEmpty else { return }
    let p = provider.index
    let codex = provider == .codex
    var info = SessInfo()
    var prev: Req? = nil
    var prevLoss: Int64 = 0
    var ttl = claudeTTL5m
    for r in chain {
        info.last = max(info.last, r.t)
        if info.cwd.isEmpty, r.cwd >= 0 { info.cwd = tb.cwds[Int(r.cwd)] }
        let price = tb.price[p][Int(r.model)]
        if price == nil { tb.unpriced[p].insert(r.model) }
        let rt = price?.rates(total: r.total, fast: r.fast != 0)
        var loss: Int64 = 0
        if let prev {
            let exp = expectedCache(prev, codex: codex)
            let l = max(0, min(exp, r.total) - r.read)
            if l >= minLoss {
                let cat = decideCategory(prev: prev, r, expected: exp, ttl: codex ? codexTTL : ttl, compacts: compacts)
                let usd = rt.map { Double(l) * (nonreadRate($0, r, codex: codex) - $0.cr) } ?? 0
                loss = l
                acc.add(provider, cat, Int(l), usd, r.t, session, counted: cat.isMiss)
                info.usd.byCategory[cat.index] += usd; info.tok[cat.index] += Int(l)
            }
        } else {
            acc.add(provider, .coldStart, Int(codex ? r.total - r.read : r.write), nil, r.t, session, counted: false)
        }
        if !codex { ttl = nextTTL(ttl, r) }
        if let rt {
            let u = requestUsd(rt, r, codex: codex)
            acc.addRequest(provider, Int(r.total), u, 0, r.t)
            info.usd.all += u
        } else {
            acc.addRequest(provider, Int(r.total), nil, Int(r.total + r.out), r.t)
        }
        prev = r
        prevLoss = loss
    }
    if !codex, let prev {
        let rt = tb.price[p][Int(prev.model)]?.rates(total: prev.total, fast: prev.fast != 0)
        let usd = rt.map { Double(max(0, prev.write - prevLoss)) * max(0, writeRate($0, prev) - $0.inn) } ?? 0
        acc.add(provider, .unreadTailWrite, Int(prev.write), usd, prev.t, session, counted: false)
        info.usd.byCategory[Category.unreadTailWrite.index] += usd; info.tok[Category.unreadTailWrite.index] += Int(prev.write)
    }
    var s = acc.info[p][session] ?? SessInfo()
    s.last = max(s.last, info.last)
    if s.cwd.isEmpty { s.cwd = info.cwd }
    for i in 0..<Category.count { s.usd.byCategory[i] += info.usd.byCategory[i]; s.tok[i] += info.tok[i] }
    s.usd.all += info.usd.all
    acc.info[p][session] = s
}

private func stableByTime(_ a: [Req]) -> [Req] {
    a.enumerated().sorted { $0.element.t != $1.element.t ? $0.element.t < $1.element.t : $0.offset < $1.offset }.map { $0.element }
}

private typealias Chain = (session: String, reqs: [Req], compacts: [Double])

/// Reads the logs and applies the rules of docs/METHOD.md.
public enum Analyzer {
    /// Reads the logs (through the index) and analyses them.
    public static func run(_ cfg: AnalyzerConfig) -> AnalysisResult {
        let files = scanFiles(claudeRoot: cfg.claudeRoot, codexRoots: cfg.codexRoots, indexPath: cfg.indexPath)
        return analyze(files, cfg)
    }

    static func analyze(_ files: [FileEntry], _ cfg: AnalyzerConfig) -> AnalysisResult {
        var modelIds = Interner(), cwdIds = Interner()
        let claude = buildClaudeChains(files, &modelIds, &cwdIds)
        let codex = buildCodexChains(files, &modelIds, &cwdIds)
        var tb = Tables(models: modelIds.names, cwds: cwdIds.names)
        for p in Provider.allCases { tb.price[p.index] = tb.models.map { cfg.prices.lookup(p, $0) } }
        let now = cfg.now.timeIntervalSince1970
        let acc = classifyAll(claude, codex, now: now, &tb)
        return aggregate(acc, tb, files, cfg, now: now)
    }

    /// Requests of a file with model and folder indexes made global.
    private static func globalize(_ f: FileEntry, _ rs: [Req], _ models: inout Interner, _ cwds: inout Interner) -> [Req] {
        let m = f.models.map { models.id($0) }
        let c = f.cwds.map { cwds.id($0) }
        return rs.map { r in
            var x = r
            x.model = m[Int(r.model)]
            x.cwd = r.cwd >= 0 ? c[Int(r.cwd)] : -1
            return x
        }
    }

    /// Claude: dedupe in file order, one chain per file. A request with no message id is never merged:
    /// without an id there is no proof two lines are the same call.
    private static func buildClaudeChains(_ files: [FileEntry], _ models: inout Interner, _ cwds: inout Interner) -> [Chain] {
        var chains: [Chain] = []
        var seen = Set<DedupeKey>()
        for f in files where !f.isCodex {
            let fresh = f.reqs.filter { $0.keyA == 0 || seen.insert($0.key).inserted }
            let kept = globalize(f, fresh, &models, &cwds).filter { models.names[Int($0.model)] != "<synthetic>" }
            if kept.isEmpty { continue }
            let base = (f.path as NSString).lastPathComponent
            chains.append((String(base.dropLast(6)), stableByTime(kept), f.compacts))
        }
        return chains
    }

    /// Codex: dedupe by response id (a request with no id is never merged), one chain per thread across all files.
    private static func buildCodexChains(_ files: [FileEntry], _ models: inout Interner, _ cwds: inout Interner) -> [Chain] {
        var chains: [Chain] = []
        var seen = Set<UInt64>()
        var index: [String: Int] = [:]
        for f in files where f.isCodex {
            let fresh = f.reqs.filter { $0.keyA == 0 || seen.insert($0.keyA).inserted }
            let g = globalize(f, fresh, &models, &cwds)
            for (i, r) in fresh.enumerated() {
                let th = f.threads[Int(r.chain)]
                let ci: Int
                if let e = index[th] { ci = e } else { ci = chains.count; index[th] = ci; chains.append((th, [], [])) }
                chains[ci].reqs.append(g[i])
            }
        }
        return chains.map { ($0.session, stableByTime($0.reqs), $0.compacts) }
    }

    private static func classifyAll(_ claude: [Chain], _ codex: [Chain], now: Double, _ tb: inout Tables) -> Acc {
        var lt = tm(); var tt = time_t(now); localtime_r(&tt, &lt)
        lt.tm_hour = 0; lt.tm_min = 0; lt.tm_sec = 0; lt.tm_isdst = -1
        var acc = Acc(since: [Double(mktime(&lt)), now - 7 * 86400, now - 30 * 86400, 0])
        for c in claude { classify(c.reqs, .claude, &acc, &tb, c.session, c.compacts) }
        for c in codex { classify(c.reqs, .codex, &acc, &tb, c.session, []) }
        return acc
    }

    private static func aggregate(_ acc: Acc, _ tb: Tables, _ files: [FileEntry], _ cfg: AnalyzerConfig, now: Double) -> AnalysisResult {
        var result = AnalysisResult()
        result.now = now
        result.pricesAsOf = cfg.prices.asOf
        for (w, name) in windowKeys.enumerated() { result.windows[name] = [.claude: acc.win[w][0], .codex: acc.win[w][1]] }
        for p in Provider.allCases { result.top[p] = acc.sess[p.index].top(10) }
        for (w, name) in windowKeys.enumerated() {
            var per: [Provider: [SessionUsd]] = [:]
            for p in Provider.allCases { per[p] = topSessions(acc.info[p.index], since: acc.since[w]) }
            result.topUsd[name] = per
        }
        for p in Provider.allCases {
            for (day, m) in acc.daily[p.index] {
                result.daily[String(format: "%04d-%02d-%02d", day / 10000, day / 100 % 100, day % 100), default: [:]][p] = m
            }
        }
        var names = Set<String>()
        for p in Provider.allCases { for m in tb.unpriced[p.index] where tb.models[Int(m)] != "None" { names.insert(p.rawValue + ":" + tb.models[Int(m)]) } }
        result.unpricedModels = names.sorted()
        for f in files {
            if f.isCodex { result.scan.codexFiles += 1; result.scan.codexSkipped += f.skipped; if f.legacy { result.scan.codexLegacy += 1 } }
            else { result.scan.claudeFiles += 1; result.scan.claudeSkipped += f.skipped }
        }
        return result
    }

    /// The ten sessions with the most wasted dollars among those seen since `since`.
    private static func topSessions(_ sessions: [String: SessInfo], since: Double) -> [SessionUsd] {
        var rows: [SessionUsd] = []
        for (id, s) in sessions {
            let wt = Category.waste.reduce(0) { $0 + s.tok[$1.index] }
            if wt <= 0 || s.last < since { continue }
            var best = Category.waste[0]
            for k in Category.waste.dropFirst() where (s.usd[k], s.tok[k.index]) > (s.usd[best], s.tok[best.index]) { best = k }
            rows.append(SessionUsd(id: id, project: s.cwd, last: Int(s.last), wasteTokens: wt, usdWaste: r6(s.usd.waste),
                                   usdTotal: r6(s.usd.total), cause: best))
        }
        rows.sort { a, b in
            if a.usdWaste != b.usdWaste { return a.usdWaste > b.usdWaste }
            if a.wasteTokens != b.wasteTokens { return a.wasteTokens > b.wasteTokens }
            return a.id < b.id
        }
        return Array(rows.prefix(10))
    }
}
