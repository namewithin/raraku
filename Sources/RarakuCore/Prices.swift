import Foundation

/// USD per token for one kind of request.
public struct Rates {
    public var inn = 0.0, cw5 = 0.0, cw1 = 0.0, cr = 0.0, out = 0.0
}

/// One model's price list: normal rates, the long-context rates (when the request is bigger than `longAbove`),
/// each with the fast-speed multiplier already applied.
public struct ModelPrice {
    var std = Rates(), stdFast = Rates()
    var long: Rates? = nil, longFast: Rates? = nil
    var longAbove = 0.0

    func rates(total: Int64, fast: Bool) -> Rates {
        if let l = long, Double(total) > longAbove { return fast ? (longFast ?? l) : l }
        return fast ? stdFast : std
    }

    init?(_ d: [String: Any]) {
        func num(_ x: Any?) -> Double? { (x as? NSNumber)?.doubleValue }
        func make(_ t: [String: Any], _ mult: Double) -> Rates {
            func v(_ k: String) -> Double { (num(t[k]) ?? 0) * mult / 1e6 }
            return Rates(inn: v("in"), cw5: v("cw5"), cw1: v("cw1"), cr: v("cr"), out: v("out"))
        }
        let mult = num(d["fast_mult"]) ?? 1
        std = make(d, 1); stdFast = make(d, mult)
        if let lg = d["long"] as? [String: Any], let above = num(lg["above"]) {
            var merged = d
            for (k, v) in lg where k != "above" { merged[k] = v }
            long = make(merged, 1); longFast = make(merged, mult); longAbove = above
        }
    }
}

/// Price tables per provider. The built-in table is compiled in; override files replace single models.
public struct Prices {
    var tables: [String: [String: ModelPrice]] = [:]
    /// Date the list prices were taken (the "_as_of" field of prices.json).
    public private(set) var asOf = ""

    /// No prices at all (for tests that add their own with `set`).
    public init() {}

    /// The table compiled into the binary.
    public static var builtin: Prices {
        var p = Prices()
        if let data = BuiltinPrices.json.data(using: .utf8) { p.merge(data) }
        return p
    }

    /// Built-in prices, then the Application Support file, then `override` (flag or RARAKU_PRICES); later ones win per model.
    public static func load(home: String, override: String?) -> Prices {
        var p = builtin
        p.merge(file: home + "/Library/Application Support/Raraku/prices.json")
        if let override { p.merge(file: override) }
        return p
    }

    /// Adds the models of a prices.json file, replacing models that already have a price. A missing or broken file changes nothing.
    public mutating func merge(file path: String) {
        if let data = FileManager.default.contents(atPath: path) { merge(data) }
    }

    mutating func merge(_ data: Data) {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        if let d = root["_as_of"] as? String { asOf = d }
        for p in Provider.allCases {
            for (name, v) in (root[p.rawValue] as? [String: Any]) ?? [:] {
                if let d = v as? [String: Any], let m = ModelPrice(d) { tables[p.rawValue, default: [:]][name] = m }
            }
        }
    }

    /// Exact model name, or the name with a trailing `-YYYYMMDD`. Anything else is unpriced.
    func lookup(_ provider: Provider, _ model: String) -> ModelPrice? {
        guard !model.isEmpty, let t = tables[provider.rawValue] else { return nil }
        if let m = t[model] { return m }
        let u = Array(model.utf8)
        guard u.count > 9, u[u.count - 9] == UInt8(ascii: "-"), u.suffix(8).allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
        return t[String(model.dropLast(9))]
    }

    /// One model's prices, in the prices.json shape (USD per million tokens). For tests.
    public mutating func set(_ provider: Provider, _ model: String, _ json: [String: Any]) {
        if let m = ModelPrice(json) { tables[provider.rawValue, default: [:]][model] = m }
    }
}
