import Foundation

/// One API request. Plain old data, so an array of these is stored as raw bytes in the index.
/// `model` and `cwd` are indexes into the file's `models` / `cwds` tables (cwd -1 = none).
public struct Req {
    var keyA: UInt64 = 0
    var keyB: UInt64 = 0
    var t: Double = 0
    var read: Int64 = 0
    var write: Int64 = 0
    var total: Int64 = 0
    var fresh: Int64 = 0
    var out: Int64 = 0
    var w1h: Int64 = 0
    var w5m: Int64 = 0
    var model: Int32 = 0
    var cwd: Int32 = -1
    var chain: Int32 = 0   // Codex: index into FileEntry.threads
    var n: UInt32 = 0
    var fast: UInt32 = 0   // Claude: usage.speed == "fast"
}

struct DedupeKey: Hashable { var a: UInt64; var b: UInt64; var n: UInt32 }

extension Req { var key: DedupeKey { DedupeKey(a: keyA, b: keyB, n: n) } }

/// Parsed content of one log file.
public struct FileEntry {
    var path: String
    var size: Int64
    var mtime: Int64
    var isCodex: Bool
    var models: [String] = []
    var cwds: [String] = []
    var threads: [String] = []
    var reqs: [Req] = []
    /// Claude: sorted times of automatic compactions (compact_boundary entries with trigger auto)
    var compacts: [Double] = []
    /// Lines that held usage data but could not be read (bad JSON, no time stamp)
    var skipped = 0
    /// Codex: the file has no `token_usage_record` lines and was read as the older `token_count` format
    var legacy = false
}

/// Small string table: first sight of a string gives it the next index.
struct Interner {
    var names: [String] = []
    var index: [String: Int32] = [:]
    mutating func id(_ s: String) -> Int32 {
        if let i = index[s] { return i }
        let i = Int32(names.count); names.append(s); index[s] = i; return i
    }
}

/// Hash of an id; no id and an empty id both give 0, which means "never merge".
func fnvId(_ s: String?) -> UInt64 { s?.isEmpty == true ? 0 : fnv(s) }

func fnv(_ s: String?) -> UInt64 {
    guard let s else { return 0 }
    var h: UInt64 = 0xcbf29ce484222325
    for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
    return h
}

/// Python's datetime.fromisoformat(...).timestamp(), with 'Z' as UTC.
func parseISO(_ s: String) -> Double? {
    let u = Array(s.utf8)
    func num(_ from: Int, _ len: Int) -> Int? {
        guard from + len <= u.count else { return nil }
        var v = 0
        for i in from..<(from + len) { guard u[i] >= 48 && u[i] <= 57 else { return nil }; v = v * 10 + Int(u[i] - 48) }
        return v
    }
    guard u.count >= 19, let y = num(0, 4), let mo = num(5, 2), let d = num(8, 2),
          let h = num(11, 2), let mi = num(14, 2), let sec = num(17, 2) else { return nil }
    var i = 19
    var micro = 0
    if i < u.count, u[i] == 46 {
        i += 1
        var digits = 0
        while i < u.count, u[i] >= 48, u[i] <= 57 {
            if digits < 6 { micro = micro * 10 + Int(u[i] - 48); digits += 1 }
            i += 1
        }
        while digits < 6 { micro *= 10; digits += 1 }
    }
    var offset: Int? = nil
    if i < u.count {
        if u[i] == 90 { offset = 0 }
        else if u[i] == 43 || u[i] == 45, let oh = num(i + 1, 2) {
            let om = (i + 3 < u.count && u[i + 3] == 58) ? (num(i + 4, 2) ?? 0) : (num(i + 3, 2) ?? 0)
            offset = (oh * 3600 + om * 60) * (u[i] == 45 ? -1 : 1)
        }
    }
    // days from civil
    let yy = mo <= 2 ? y - 1 : y
    let era = yy / 400
    let yoe = yy - era * 400
    let doy = (153 * (mo + (mo > 2 ? -3 : 9)) + 2) / 5 + d - 1
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
    let days = era * 146097 + doe - 719468
    var secs = days * 86400 + h * 3600 + mi * 60 + sec
    if let offset { secs -= offset }
    else {  // naive time: local
        var tmv = tm(); tmv.tm_year = Int32(y - 1900); tmv.tm_mon = Int32(mo - 1); tmv.tm_mday = Int32(d)
        tmv.tm_hour = Int32(h); tmv.tm_min = Int32(mi); tmv.tm_sec = Int32(sec); tmv.tm_isdst = -1
        secs = Int(mktime(&tmv))
    }
    return Double(secs * 1_000_000 + micro) / 1_000_000
}

// MARK: lenient decoding (a wrong type becomes "missing", like `x or 0` in the reference)

struct LNum: Decodable {
    var v: Int64
    init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if let i = try? c.decode(Int64.self) { v = i }
        else if let x = try? c.decode(Double.self), x.isFinite, abs(x) < 1e18 { v = Int64(x) }
        else { v = 0 }
    }
}

private struct AnyKey: CodingKey {
    var stringValue: String; var intValue: Int? { nil }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { return nil }
    init(_ name: String) { stringValue = name }
}

struct CUsage: Decodable {
    var empty = true
    var type: String?
    var speed: String?
    var input = 0 as Int64, read = 0 as Int64, write = 0 as Int64, w1h = 0 as Int64, w5m = 0 as Int64, out = 0 as Int64
    var iterations: [CUsage]?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        empty = c.allKeys.isEmpty
        func s(_ k: String) -> String? { (try? c.decodeIfPresent(String.self, forKey: AnyKey(k))) ?? nil }
        func n(_ k: String) -> Int64 { ((try? c.decodeIfPresent(LNum.self, forKey: AnyKey(k))) ?? nil)?.v ?? 0 }
        type = s("type"); speed = s("speed")
        out = n("output_tokens")
        input = n("input_tokens"); read = n("cache_read_input_tokens"); write = n("cache_creation_input_tokens")
        if let cc = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("cache_creation")) {
            func m(_ k: String) -> Int64 { ((try? cc.decodeIfPresent(LNum.self, forKey: AnyKey(k))) ?? nil)?.v ?? 0 }
            w1h = m("ephemeral_1h_input_tokens"); w5m = m("ephemeral_5m_input_tokens")
        }
        iterations = (try? c.decodeIfPresent([CUsage].self, forKey: AnyKey("iterations"))) ?? nil
    }
}

struct CMsg: Decodable {
    var id: String?; var model: String?; var usage: CUsage?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        id = (try? c.decodeIfPresent(String.self, forKey: AnyKey("id"))) ?? nil
        model = (try? c.decodeIfPresent(String.self, forKey: AnyKey("model"))) ?? nil
        usage = (try? c.decodeIfPresent(CUsage.self, forKey: AnyKey("usage"))) ?? nil
    }
}

struct CLine: Decodable {
    var type: String?; var timestamp: String?; var requestId: String?; var cwd: String?; var message: CMsg?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        cwd = (try? c.decodeIfPresent(String.self, forKey: AnyKey("cwd"))) ?? nil
        type = (try? c.decodeIfPresent(String.self, forKey: AnyKey("type"))) ?? nil
        timestamp = (try? c.decodeIfPresent(String.self, forKey: AnyKey("timestamp"))) ?? nil
        requestId = (try? c.decodeIfPresent(String.self, forKey: AnyKey("requestId"))) ?? nil
        message = (try? c.decodeIfPresent(CMsg.self, forKey: AnyKey("message"))) ?? nil
    }
}

/// A "compact_boundary" system line: only what the compact-loop rule needs.
struct CCompact: Decodable {
    var subtype: String?; var timestamp: String?; var trigger: String?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        subtype = (try? c.decodeIfPresent(String.self, forKey: AnyKey("subtype"))) ?? nil
        timestamp = (try? c.decodeIfPresent(String.self, forKey: AnyKey("timestamp"))) ?? nil
        if let m = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: AnyKey("compactMetadata")) {
            trigger = (try? m.decodeIfPresent(String.self, forKey: AnyKey("trigger"))) ?? nil
        }
    }
}

struct XUsage: Decodable {
    var input = 0 as Int64, cached = 0 as Int64, cacheWrite = 0 as Int64, out = 0 as Int64
    var reasoning = 0 as Int64, totalTokens = 0 as Int64
    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        func n(_ k: String) -> Int64 { ((try? c.decodeIfPresent(LNum.self, forKey: AnyKey(k))) ?? nil)?.v ?? 0 }
        input = n("input_tokens"); cached = n("cached_input_tokens"); cacheWrite = n("cache_write_input_tokens"); out = n("output_tokens")
        reasoning = n("reasoning_output_tokens"); totalTokens = n("total_tokens")
    }
    /// All counters; the legacy reader treats two equal values as "no new request".
    var fields: [Int64] { [input, cached, cacheWrite, out, reasoning, totalTokens] }
}

/// `payload.info` of a legacy `token_count` event.
struct XInfo: Decodable {
    var total = XUsage(), last = XUsage()
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        total = ((try? c.decodeIfPresent(XUsage.self, forKey: AnyKey("total_token_usage"))) ?? nil) ?? XUsage()
        last = ((try? c.decodeIfPresent(XUsage.self, forKey: AnyKey("last_token_usage"))) ?? nil) ?? XUsage()
    }
}

struct XPayload: Decodable {
    var type: String?, id: String?, threadId: String?, responseId: String?, model: String?, cwd: String?
    var usage: XUsage?
    var info: XInfo?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        func s(_ k: String) -> String? { (try? c.decodeIfPresent(String.self, forKey: AnyKey(k))) ?? nil }
        type = s("type"); id = s("id")
        threadId = s("thread_id"); responseId = s("response_id"); model = s("model"); cwd = s("cwd")
        usage = (try? c.decodeIfPresent(XUsage.self, forKey: AnyKey("usage"))) ?? nil
        info = (try? c.decodeIfPresent(XInfo.self, forKey: AnyKey("info"))) ?? nil
    }
}

struct XLine: Decodable {
    var type: String?; var timestamp: String?; var payload: XPayload?
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: AnyKey.self)
        type = (try? c.decodeIfPresent(String.self, forKey: AnyKey("type"))) ?? nil
        timestamp = (try? c.decodeIfPresent(String.self, forKey: AnyKey("timestamp"))) ?? nil
        payload = (try? c.decodeIfPresent(XPayload.self, forKey: AnyKey("payload"))) ?? nil
    }
}

// MARK: line walking

private func has(_ p: UnsafeRawPointer, _ len: Int, _ needle: StaticString) -> Bool {
    memmem(p, len, needle.utf8Start, needle.utf8CodeUnitCount) != nil
}

/// Calls `body(offset, length)` for every line of the buffer.
private func eachLine(_ raw: UnsafeRawBufferPointer, _ body: (Int, Int) -> Void) {
    guard let base = raw.baseAddress else { return }
    let n = raw.count
    var pos = 0
    while pos < n {
        let end: Int
        if let nl = memchr(base + pos, 10, n - pos) { end = base.distance(to: UnsafeRawPointer(nl)) } else { end = n }
        body(pos, end - pos)
        pos = end + 1
    }
}

private func mapFile(_ path: String) -> Data? {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped), !data.isEmpty else { return nil }
    return data
}

/// Reads one Claude log into `e` (requests, models, folders, automatic compactions, unreadable lines).
func parseClaude(path: String, into e: inout FileEntry) {
    guard let data = mapFile(path) else { return }
    var out: [Req] = []
    var compacts: [Double] = []
    var skipped = 0
    var models = Interner(), cwds = Interner()
    let dec = JSONDecoder()
    data.withUnsafeBytes { raw in
        eachLine(raw) { off, len in
            guard let base = raw.baseAddress else { return }
            let p = base + off
            if has(p, len, "compact_boundary"),
               let d = try? dec.decode(CCompact.self, from: Data(bytes: p, count: len)), d.subtype == "compact_boundary",
               d.trigger == "auto", let ts = d.timestamp, let t = parseISO(ts) {
                compacts.append(t)
            }
            guard has(p, len, "\"usage\""), has(p, len, "\"assistant\"") else { return }
            guard let d = try? dec.decode(CLine.self, from: Data(bytes: p, count: len)) else { skipped += 1; return }
            guard d.type == "assistant", let m = d.message, let u = m.usage, !u.empty else { return }
            guard let ts = d.timestamp, let t = parseISO(ts) else { skipped += 1; return }
            let a = fnvId(m.id), b = fnv(d.requestId)
            let model = models.id(m.model ?? "None")
            let cwd: Int32 = d.cwd.flatMap { $0.isEmpty ? nil : cwds.id($0) } ?? -1
            let its = (u.iterations ?? []).filter { $0.type == "message" }
            for (n, it) in (its.isEmpty ? [u] : its).enumerated() {
                var r = Req()
                r.keyA = a; r.keyB = b; r.n = UInt32(n); r.t = t; r.model = model; r.cwd = cwd
                r.read = it.read; r.write = it.write; r.w1h = it.w1h; r.w5m = it.w5m
                r.fresh = it.input; r.out = it.out
                r.total = it.read + it.write + it.input
                r.fast = u.speed == "fast" ? 1 : 0
                out.append(r)
            }
        }
    }
    e.reqs = out; e.models = models.names; e.cwds = cwds.names; e.compacts = compacts.sorted(); e.skipped = skipped
}

/// Reads one Codex log into `e`. Newer logs have `token_usage_record` lines. A file without any is read as the
/// older format: one request per `token_count` event whose running total changed.
func parseCodex(path: String, into e: inout FileEntry) {
    guard let data = mapFile(path) else { return }
    var out: [Req] = []
    var threads: [String] = [], index: [String: Int32] = [:]
    var models = Interner()
    var cwd: String? = nil          // the first session_meta line decides, even when its cwd is empty
    var metaId: String? = nil
    var sawRecord = false
    var skippedRecords = 0
    var legacyLines: [(off: Int, len: Int)] = []   // token_count and turn_context lines, kept in case this is an old file
    let dec = JSONDecoder()
    data.withUnsafeBytes { raw in
        eachLine(raw) { off, len in
            guard let base = raw.baseAddress else { return }
            let p = base + off
            if cwd == nil, has(p, len, "session_meta") {
                if let d = try? dec.decode(XLine.self, from: Data(bytes: p, count: len)), d.type == "session_meta" {
                    cwd = d.payload?.cwd ?? ""
                    metaId = d.payload?.id
                }
            }
            if !sawRecord, has(p, len, "token_count") || has(p, len, "turn_context") { legacyLines.append((off, len)) }
            guard has(p, len, "token_usage_record") else { return }
            guard let d = try? dec.decode(XLine.self, from: Data(bytes: p, count: len)) else { skippedRecords += 1; return }
            guard d.type == "token_usage_record" else { return }
            sawRecord = true
            legacyLines = []
            guard let pl = d.payload, let ts = d.timestamp, let t = parseISO(ts) else { skippedRecords += 1; return }
            let u = pl.usage ?? XUsage()
            if u.input <= 0 { return }
            let th = pl.threadId ?? ""
            let ci: Int32
            if let x = index[th] { ci = x } else { ci = Int32(threads.count); index[th] = ci; threads.append(th) }
            var r = Req()
            r.keyA = fnvId(pl.responseId); r.t = t; r.model = models.id(pl.model ?? "None"); r.chain = ci
            r.read = u.cached; r.write = u.cacheWrite; r.total = u.input; r.fresh = u.input - u.cached; r.out = u.out
            out.append(r)
        }
        guard !sawRecord else { return }
        // old format
        var skippedLegacy = 0
        var model = "None"
        var prev: [Int64]? = nil
        let stem = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let th = (metaId ?? "").isEmpty ? stem : (metaId ?? stem)
        threads = [th]
        for (off, len) in legacyLines {
            guard let base = raw.baseAddress else { return }
            let p = base + off
            if has(p, len, "turn_context") {
                if let d = try? dec.decode(XLine.self, from: Data(bytes: p, count: len)), d.type == "turn_context",
                   let m = d.payload?.model { model = m }
            }
            guard has(p, len, "token_count") else { continue }
            guard let d = try? dec.decode(XLine.self, from: Data(bytes: p, count: len)) else { skippedLegacy += 1; continue }
            guard d.type == "event_msg", let pl = d.payload, pl.type == "token_count" else { continue }
            guard let ts = d.timestamp, let t = parseISO(ts) else { skippedLegacy += 1; continue }
            guard let info = pl.info else { continue }
            let f = info.total.fields
            if f == prev { continue }
            prev = f
            let u = info.last
            if u.input <= 0 { continue }
            var r = Req()
            r.t = t; r.model = models.id(model); r.chain = 0
            r.read = u.cached; r.write = u.cacheWrite; r.total = u.input; r.fresh = u.input - u.cached; r.out = u.out
            out.append(r)
        }
        e.skipped = skippedRecords + skippedLegacy   // a malformed record can still be all there is
    }
    if sawRecord { e.skipped = skippedRecords }
    else { e.legacy = !out.isEmpty }   // a file with no token events at all is not an old-format file
    var cwds: [String] = []
    if let c = cwd, !c.isEmpty {
        cwds = [c]
        for i in out.indices { out[i].cwd = 0 }
    }
    e.reqs = out; e.threads = threads; e.models = models.names; e.cwds = cwds
}
