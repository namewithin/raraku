import Foundation
import XCTest
@testable import RarakuCore

final class AnalyzerTests: XCTestCase {
    var dir = URL(fileURLWithPath: "/")
    var claudeRoot: String { dir.path + "/claude" }
    var codexRoot: String { dir.path + "/codex" }
    /// fixed "now": local noon of 2026-06-15
    let now: Date = {
        var c = DateComponents(); c.year = 2026; c.month = 6; c.day = 15; c.hour = 12
        return Calendar.current.date(from: c) ?? Date(timeIntervalSince1970: 1_781_517_600)
    }()

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("raraku-" + UUID().uuidString)
        try FileManager.default.createDirectory(atPath: claudeRoot + "/-work-demo-app", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: codexRoot, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    // MARK: fixtures

    func iso(_ secondsAgo: Double) -> String {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: now.addingTimeInterval(-secondsAgo))
    }

    /// One Claude assistant line. `id: nil` leaves out message.id; `split: false` leaves out the 5m/1h split.
    func claudeLine(id: String?, ago: Double, read: Int = 0, write: Int = 0, fresh: Int = 0, w1h: Int? = nil,
                    model: String = "claude-x", iterations: String? = nil, out: Int = 0, speed: String? = nil,
                    cwd: String? = nil, split: Bool = true) -> String {
        let w = w1h ?? write
        let it = iterations.map { ",\"iterations\":" + $0 } ?? ""
        let sp = speed.map { ",\"speed\":\"" + $0 + "\"" } ?? ""
        let cw = cwd.map { ",\"cwd\":\"" + $0 + "\"" } ?? ""
        let sc = split ? ",\"cache_creation\":{\"ephemeral_1h_input_tokens\":\(w),\"ephemeral_5m_input_tokens\":\(write - w)}" : ""
        let mid = id.map { "\"id\":\"msg-\($0)\"," } ?? ""
        let rid = id ?? "none"
        return "{\"type\":\"assistant\"\(cw),\"timestamp\":\"\(iso(ago))\",\"requestId\":\"req-\(rid)\",\"message\":{\(mid)\"model\":\"\(model)\",\"usage\":{\"output_tokens\":\(out)\(sp),\"input_tokens\":\(fresh),\"cache_read_input_tokens\":\(read),\"cache_creation_input_tokens\":\(write)\(sc)\(it)}}}"
    }

    @discardableResult
    func writeClaude(_ session: String, _ lines: [String], project: String = "-work-demo-app") throws -> String {
        let p = claudeRoot + "/\(project)/\(session).jsonl"
        try (lines.joined(separator: "\n") + "\n").write(toFile: p, atomically: true, encoding: .utf8)
        return p
    }

    /// One Codex `token_usage_record` line. `resp: nil` leaves out response_id.
    func codexLine(resp: String?, thread: String = "T1", ago: Double, input: Int, cached: Int, model: String = "gpt", out: Int = 0) -> String {
        let rid = resp.map { ",\"response_id\":\"" + $0 + "\"" } ?? ""
        return "{\"timestamp\":\"\(iso(ago))\",\"type\":\"token_usage_record\",\"payload\":{\"thread_id\":\"\(thread)\"\(rid),\"model\":\"\(model)\",\"usage\":{\"input_tokens\":\(input),\"cached_input_tokens\":\(cached),\"output_tokens\":\(out)}}}"
    }

    /// One legacy `token_count` event: `total` is the running total, `input`/`cached` the last request.
    func legacyCount(ago: Double, total: Int, input: Int, cached: Int) -> String {
        let tot = "{\"input_tokens\":\(total),\"cached_input_tokens\":0,\"cache_write_input_tokens\":0,\"output_tokens\":0,\"reasoning_output_tokens\":0,\"total_tokens\":\(total)}"
        let last = "{\"input_tokens\":\(input),\"cached_input_tokens\":\(cached),\"cache_write_input_tokens\":0,\"output_tokens\":100,\"reasoning_output_tokens\":0,\"total_tokens\":\(input + 100)}"
        return "{\"timestamp\":\"\(iso(ago))\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":{\"total_token_usage\":\(tot),\"last_token_usage\":\(last)}}}"
    }

    func writeCodex(_ name: String, _ lines: [String]) throws {
        try (lines.joined(separator: "\n") + "\n").write(toFile: codexRoot + "/\(name).jsonl", atomically: true, encoding: .utf8)
    }

    func analyze(_ prices: Prices = Prices()) -> AnalysisResult {
        Analyzer.run(AnalyzerConfig(claudeRoot: claudeRoot, codexRoots: [codexRoot], indexPath: nil, now: now, prices: prices))
    }

    /// Made-up prices (USD per million tokens) so the expected dollars are easy to compute by hand.
    var prices: Prices {
        var p = Prices()
        p.set(.claude, "claude-p", ["in": 10, "cw5": 12.5, "cw1": 20, "cr": 1, "out": 50, "fast_mult": 2])
        p.set(.claude, "claude-cheap", ["in": 1, "cw5": 1.25, "cw1": 2, "cr": 0.1, "out": 5])
        p.set(.codex, "gpt-p", ["in": 2, "cr": 0.5, "out": 8, "long": ["above": 200000, "in": 4, "cr": 1, "out": 12]])
        return p
    }

    /// One session, model claude-p, 100000 tokens written (5m cache) on 2026-06-12 and again on 2026-06-13 after the cache expired.
    func writeExpiredSession(_ name: String = "s1", model: String = "claude-p", cwd: String? = "/work/demo-app") throws {
        try writeClaude(name, [claudeLine(id: name + "1", ago: 3 * 86400, write: 100000, w1h: 0, model: model, cwd: cwd),
                               claudeLine(id: name + "2", ago: 2 * 86400, write: 100000, w1h: 0, model: model, cwd: cwd)])
    }

    func close(_ a: Double, _ b: Double, _ eps: Double = 1e-6) -> Bool { abs(a - b) < eps }

    // MARK: Claude

    func testClaudeExpiry() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 12 * 3600, write: 159644),
                               claudeLine(id: "2", ago: 3600, read: 0, write: 159644)])
        let r = analyze()
        XCTAssert(r.claude[.expired] == 159644)
        XCTAssert(r.claude.count(.expired) == 1)
        XCTAssert(r.claude[.invalidated] == 0)
    }

    func testClaudeCompaction() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 600, write: 100000),
                               claudeLine(id: "2", ago: 540, read: 0, write: 30000)])
        let r = analyze()
        XCTAssert(r.claude[.compaction] == 30000)
        XCTAssert(r.claude[.expired] == 0)
        XCTAssert(r.claude[.invalidated] == 0)
    }

    func compactLine(ago: Double, trigger: String) -> String {
        "{\"type\":\"system\",\"subtype\":\"compact_boundary\",\"timestamp\":\"\(iso(ago))\",\"compactMetadata\":{\"trigger\":\"\(trigger)\",\"preTokens\":150000}}"
    }

    func testClaudeCompactLoop() throws {
        // auto compact, prompt stays at 80%+ (105k -> 145k, 60k read): the 45k miss is compact_loop
        // auto compact, prompt shrinks below 80%: compaction (info)
        // manual compact, prompt stays: invalidated
        try writeClaude("s1", [claudeLine(id: "1", ago: 900, write: 100000, model: "claude-p"),
                               claudeLine(id: "2", ago: 840, read: 100000, write: 5000, model: "claude-p"),
                               compactLine(ago: 800, trigger: "auto"),
                               claudeLine(id: "3", ago: 798, read: 60000, write: 85000, model: "claude-p"),
                               claudeLine(id: "4", ago: 750, read: 145000, write: 2000, model: "claude-p"),
                               compactLine(ago: 700, trigger: "auto"),
                               claudeLine(id: "5", ago: 698, read: 20000, write: 10000, model: "claude-p"),
                               compactLine(ago: 600, trigger: "manual"),
                               claudeLine(id: "6", ago: 598, read: 5000, write: 30000, model: "claude-p")])
        let r = analyze(prices)
        XCTAssert(r.claude[.compactLoop] == 45000)
        XCTAssert(r.claude[.compaction] == 10000)
        XCTAssert(r.claude[.invalidated] == 25000)
        XCTAssert(r.claude[.expired] == 0)
        XCTAssert(r.top[.claude]!.first?.id == "s1")
        let usd = r.claude.dollars(.compactLoop)
        XCTAssert(usd > 0 && close(r.claude.usdWaste, r.claude.dollars(.expired) + r.claude.dollars(.invalidated)
            + r.claude.dollars(.modelSwitch) + r.claude.dollars(.unreadTailWrite) + usd))
        XCTAssert(MenuModel(r).topSessions["all"]![.claude]!.first?.cause == .compactLoop)
        XCTAssert(r.codex[.compactLoop] == 0)
    }

    func testClaudeNoMissAfter35MinGap() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 4000, read: 100000, write: 5000),
                               claudeLine(id: "2", ago: 4000 - 35 * 60, read: 105000, write: 100, fresh: 10)])
        let r = analyze()
        XCTAssert(r.claude[.expired] == 0)
        XCTAssert(r.claude[.invalidated] == 0)
    }

    func testClaudeAdvisorIterations() throws {
        let its = "[{\"type\":\"message\",\"input_tokens\":10,\"cache_read_input_tokens\":100000,\"cache_creation_input_tokens\":1000},"
            + "{\"type\":\"advisor_message\",\"input_tokens\":5,\"cache_read_input_tokens\":200000,\"cache_creation_input_tokens\":0},"
            + "{\"type\":\"message\",\"input_tokens\":5,\"cache_read_input_tokens\":101000,\"cache_creation_input_tokens\":500}]"
        try writeClaude("s1", [claudeLine(id: "1", ago: 100, read: 301000, write: 1500, fresh: 20, iterations: its)])
        let r = analyze()
        XCTAssert(r.claude.inputTotal == 101010 + 101505)
        XCTAssert(r.claude[.expired] + r.claude[.invalidated] + r.claude[.compaction] + r.claude[.modelSwitch] == 0)
    }

    func testClaudeDuplicateLinesDeduped() throws {
        let a = claudeLine(id: "1", ago: 300, read: 0, write: 50000)
        try writeClaude("s1", [a, a, a, claudeLine(id: "2", ago: 200, read: 50000, write: 100)])
        try writeClaude("s2", [a])  // same message in another file
        let r = analyze()
        XCTAssert(r.claude.inputTotal == 50000 + 50100)
        XCTAssert(r.claude[.invalidated] + r.claude[.expired] == 0)
    }

    func testClaudeUncachedTailNotExpected() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 300, read: 29504, write: 7572, fresh: 8797),
                               claudeLine(id: "2", ago: 200, read: 37076, write: 100, fresh: 50)])
        let r = analyze()
        XCTAssert(r.claude[.invalidated] + r.claude[.expired] + r.claude[.compaction] == 0)
    }

    func testClaudeWarmInvalidation() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 300, read: 151738, write: 1229),
                               claudeLine(id: "2", ago: 210, read: 60435, write: 92532, fresh: 10)])
        let r = analyze()
        XCTAssert(r.claude[.invalidated] == 151738 + 1229 - 60435)
        XCTAssert(r.claude[.expired] == 0)
    }

    func testUnreadTailWrite() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 300, write: 3000),
                               claudeLine(id: "2", ago: 200, read: 3000, write: 7777)])
        XCTAssert(analyze().claude[.unreadTailWrite] == 7777)
    }

    // MARK: Codex

    func testCodexExpiry() throws {
        try writeCodex("a", [codexLine(resp: "r1", ago: 3 * 3600, input: 100000, cached: 90000),
                             codexLine(resp: "r2", ago: 3600, input: 101000, cached: 5000)])
        let r = analyze()
        XCTAssert(r.codex[.expired] == 95000)
        XCTAssert(r.codex[.invalidated] == 0)
    }

    func testCodexLagNoiseIgnored() throws {
        try writeCodex("a", [codexLine(resp: "r1", ago: 300, input: 100000, cached: 50000),
                             codexLine(resp: "r2", ago: 240, input: 110000, cached: 98000)])
        let r = analyze()
        XCTAssert(r.codex[.expired] + r.codex[.invalidated] + r.codex[.compaction] + r.codex[.modelSwitch] == 0)
    }

    func testCodexForkReplayDeduped() throws {
        let r1 = codexLine(resp: "r1", ago: 300, input: 10000, cached: 0)
        let r2 = codexLine(resp: "r2", ago: 200, input: 12000, cached: 10000)
        try writeCodex("a", [r1, r2])
        try writeCodex("b", [r1, r2, codexLine(resp: "r3", ago: 100, input: 14000, cached: 12000)])
        let r = analyze()
        XCTAssert(r.codex.inputTotal == 10000 + 12000 + 14000)
    }

    // MARK: windows and top sessions

    func testWindowFilter() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 3 * 86400, write: 50000),
                               claudeLine(id: "2", ago: 2 * 86400, read: 0, write: 50000)])
        let r = analyze()
        XCTAssert(r.windows["today"]![.claude]![.expired] == 0)
        for w in ["7d", "30d", "all"] { XCTAssertEqual(r.windows[w]![.claude]![.expired], 50000, w) }
    }

    func testTopSessions() throws {
        // A: expired 40000, tail 1000 -> 41000
        try writeClaude("sA", [claudeLine(id: "a1", ago: 20000, write: 40000), claudeLine(id: "a2", ago: 10000, read: 0, write: 1000, fresh: 39000)])
        // B: invalidated 60000 (compaction is not counted), tail 0 -> 60000
        try writeClaude("sB", [claudeLine(id: "b1", ago: 900, read: 60000, write: 0),
                               claudeLine(id: "b2", ago: 800, read: 0, write: 0, fresh: 60000),
                               claudeLine(id: "b3", ago: 700, read: 0, write: 0, fresh: 1000)])
        // C: only a cold start and tail 500 -> 500
        try writeClaude("sC", [claudeLine(id: "c1", ago: 100, write: 500)])
        let top = analyze().top[.claude]!
        XCTAssert(top.map { $0.id } == ["sB", "sA", "sC"])
        XCTAssert(top.map { $0.tokens } == [60000, 41000, 500])
    }

    // MARK: MenuModel

    func testMenuModelWindows() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 3 * 86400, write: 50000),
                               claudeLine(id: "2", ago: 2 * 86400, read: 0, write: 50000)],
                        project: "-work-demo-app")
        try writeCodex("a", [codexLine(resp: "r1", ago: 3 * 3600, input: 100000, cached: 90000),
                             codexLine(resp: "r2", ago: 3600, input: 101000, cached: 5000)])
        let r = analyze()
        let m = MenuModel(r)
        for w in windowKeys {
            for p in Provider.allCases {
                let t = r.windows[w]![p]!, pm = m.windows[w]![p]!
                XCTAssert(pm.wasteRows.map { $0.key } == ["expired", "invalidated", "model_switch", "unread_tail_write", "compact_loop"])
                XCTAssert(pm.infoRows.map { $0.key } == ["compaction", "cold_start"])
                XCTAssert(pm.wasteRows.map { $0.tokens } == Category.waste.map { t[$0] })
                XCTAssert(pm.wasteTotal == pm.wasteRows.reduce(0) { $0 + $1.tokens })
                XCTAssert(pm.inputTotal == t.inputTotal)
            }
        }
        XCTAssert(m.windows["today"]![.claude]!.wasteTotal == 0)
        XCTAssert(m.windows["7d"]![.claude]!.wasteTotal == 100000)  // expired + tail write
        XCTAssert(m.windows["all"]![.claude]!.wasteTotal == 100000)
        XCTAssert(m.topSessions["all"]![.claude]!.first?.id == "s1")
        XCTAssert(m.days.count == 30 && m.chart[.claude]?.count == 150)
    }

    func testMenuModelColdStartIsInfo() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 300, write: 90000),
                               claudeLine(id: "2", ago: 200, read: 0, write: 20000)])  // compaction 20000, tail 20000
        let r = analyze()
        let pm = MenuModel(r).windows["all"]![.claude]!
        XCTAssert(pm.infoRows.first { $0.key == "cold_start" }!.tokens == 90000)
        XCTAssert(pm.infoRows.first { $0.key == "compaction" }!.tokens == 20000)
        XCTAssert(!(pm.wasteRows.contains { $0.key == "cold_start" || $0.key == "compaction" }))
        XCTAssert(pm.wasteTotal == 20000)  // only the tail write
        XCTAssert(pm.wasteRows.map { $0.key } == ["expired", "invalidated", "model_switch", "unread_tail_write", "compact_loop"])
    }

    // MARK: money

    func testRequestCostClaude() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 300, read: 2000, write: 3000, fresh: 1000, w1h: 1000, model: "claude-p", out: 100)])
        // 1000 fresh x10 + 2000 read x1 + 2000 5m write x12.5 + 1000 1h write x20 + 100 out x50
        XCTAssert(close(analyze(prices).windows["all"]![.claude]!.usdTotal, 0.062))
        // fast speed doubles every rate
        try writeClaude("s2", [claudeLine(id: "2", ago: 300, read: 2000, write: 3000, fresh: 1000, w1h: 1000, model: "claude-p", out: 100, speed: "fast")])
        XCTAssert(close(analyze(prices).windows["all"]![.claude]!.usdTotal, 0.062 + 0.124))
    }

    func testRequestCostCodexLongTier() throws {
        try writeCodex("a", [codexLine(resp: "r1", thread: "T1", ago: 300, input: 300000, cached: 100000, model: "gpt-p", out: 1000),
                             codexLine(resp: "r2", thread: "T2", ago: 200, input: 1000, cached: 0, model: "gpt-p")])
        // long: 200000 x4 + 100000 x1 + 1000 x12 = 0.912; normal: 1000 x2 = 0.002
        XCTAssert(close(analyze(prices).windows["all"]![.codex]!.usdTotal, 0.914))
    }

    func testWasteUsdBlendedRate() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 12 * 3600, write: 100000, w1h: 100000, model: "claude-p"),
                               claudeLine(id: "2", ago: 3600, write: 50000, fresh: 50000, w1h: 0, model: "claude-p")])
        let t = analyze(prices).windows["all"]![.claude]!
        XCTAssert(t[.expired] == 100000)
        // blended price of the missed tokens (half fresh x10, half 5m write x12.5) minus the read price x1
        XCTAssert(close(t.dollars(.expired), 100000 * (11.25 - 1) / 1e6))
    }

    func testTailNotDoubleCharged() throws {
        try writeExpiredSession("s1")
        // tail 100000 is the same tokens that already count as expired: no extra dollars
        // a second session whose only write is never read: 40000 x (12.5 - 10)
        try writeClaude("s2", [claudeLine(id: "t1", ago: 300, write: 40000, w1h: 0, model: "claude-p")])
        let t = analyze(prices).windows["all"]![.claude]!
        XCTAssert(close(t.dollars(.expired), 100000 * (12.5 - 1) / 1e6))
        XCTAssert(close(t.dollars(.unreadTailWrite), 40000 * 2.5 / 1e6))
        XCTAssert(close(t.usdWaste, 1.15 + 0.1))
    }

    func testPriceLookupDateSuffixOnly() throws {
        let p = prices
        XCTAssert(p.lookup(.claude, "claude-p") != nil)
        XCTAssert(p.lookup(.claude, "claude-p-20260101") != nil)
        XCTAssert(p.lookup(.claude, "claude-p-latest") == nil)
        XCTAssert(p.lookup(.claude, "claude-p-2026") == nil)
        XCTAssert(p.lookup(.claude, "claude-p-202601011") == nil)
        XCTAssert(p.lookup(.claude, "") == nil)
        XCTAssert(p.lookup(.codex, "claude-p") == nil)
        try writeClaude("s1", [claudeLine(id: "1", ago: 300, write: 1000, model: "claude-p-20260101")])
        try writeClaude("s2", [claudeLine(id: "2", ago: 300, write: 1000, model: "claude-p-latest")])
        let r = analyze(p)
        XCTAssert(r.unpricedModels == ["claude:claude-p-latest"])
        XCTAssert(close(r.windows["all"]![.claude]!.usdTotal, 1000 * 20 / 1e6))
    }

    func testPricesOverrideFile() throws {
        let home = dir.path + "/home"
        let supp = home + "/Library/Application Support/Raraku"
        try FileManager.default.createDirectory(atPath: supp, withIntermediateDirectories: true)
        func rate(_ p: Prices) -> Double? { p.lookup(.claude, "claude-p")?.rates(total: 1, fast: false).inn }
        let model = "\"claude\":{\"claude-p\":"
        // no override anywhere: the built-in table has no such model
        XCTAssertNil(rate(Prices.load(home: dir.path + "/empty", override: nil)))
        // Application Support file adds it
        try ("{" + model + "{\"in\":1}}}").write(toFile: supp + "/prices.json", atomically: true, encoding: .utf8)
        XCTAssertEqual(rate(Prices.load(home: home, override: nil)) ?? -1, 1e-6, accuracy: 1e-12)
        // an explicit file (flag or RARAKU_PRICES) wins over the Application Support file
        let explicit = dir.path + "/explicit.json"
        try ("{" + model + "{\"in\":7}}}").write(toFile: explicit, atomically: true, encoding: .utf8)
        XCTAssertEqual(rate(Prices.load(home: home, override: explicit)) ?? -1, 7e-6, accuracy: 1e-12)
    }

    func testPricesOverrideMerges() throws {
        var p = prices
        let file = dir.path + "/part.json"
        try "{\"claude\":{\"claude-p\":{\"in\":1}}}".write(toFile: file, atomically: true, encoding: .utf8)
        p.merge(file: file)
        // the model in the file is replaced as a whole: fields it leaves out become 0
        let r = p.lookup(.claude, "claude-p")?.rates(total: 1, fast: false)
        XCTAssertEqual(r?.inn ?? -1, 1e-6, accuracy: 1e-12)
        XCTAssertEqual(r?.cr ?? -1, 0, accuracy: 1e-12)
        // models the file does not name keep their prices
        XCTAssertEqual(p.lookup(.claude, "claude-cheap")?.rates(total: 1, fast: false).cr ?? -1, 0.1e-6, accuracy: 1e-12)
        XCTAssertNotNil(p.lookup(.codex, "gpt-p"))
        // a missing or broken file changes nothing
        try "not json".write(toFile: file, atomically: true, encoding: .utf8)
        p.merge(file: file)
        p.merge(file: dir.path + "/missing.json")
        XCTAssertEqual(p.lookup(.claude, "claude-p")?.rates(total: 1, fast: false).inn ?? -1, 1e-6, accuracy: 1e-12)
    }

    func testBuiltinPricesMatchFile() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: repo.appendingPathComponent("Resources/prices.json")))
        let builtin = try JSONSerialization.jsonObject(with: Data(BuiltinPrices.json.utf8))
        XCTAssertTrue((file as? NSDictionary)?.isEqual(builtin) == true, "run scripts/gen_prices.sh")
        XCTAssertEqual(Prices.builtin.asOf, "2026-12-22")
    }

    func testUnpricedModelFlagged() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 300, write: 1000, fresh: 10, model: "claude-mystery", out: 50)])
        try writeCodex("a", [codexLine(resp: "r1", ago: 300, input: 2000, cached: 500, model: "gpt-mystery", out: 7)])
        let r = analyze(prices)
        XCTAssert(r.unpricedModels == ["claude:claude-mystery", "codex:gpt-mystery"])
        let c = r.windows["all"]![.claude]!, x = r.windows["all"]![.codex]!
        XCTAssert(c.unpricedTokens == 1010 + 50)
        XCTAssert(x.unpricedTokens == 2000 + 7)
        XCTAssert(c.usdTotal == 0 && x.usdTotal == 0)
        XCTAssert(MenuModel(r).windows["all"]![.claude]!.unpricedTokens == 1060)
    }

    func testDailySeries() throws {
        try writeExpiredSession("s1")
        let r = analyze(prices)
        XCTAssert(close(r.daily("2026-06-12", .claude).total, 1.25))
        XCTAssert(close(r.daily("2026-06-13", .claude).total, 1.25))
        XCTAssert(close(r.daily("2026-06-13", .claude)[.expired], 1.15))
        XCTAssert(close(r.daily("2026-06-13", .claude).waste, 1.15))
        XCTAssert(r.daily("2026-06-12", .claude).waste == 0)
        XCTAssert(r.daily("2026-06-14", .claude).total == 0)
        XCTAssert(r.daily("2026-06-13", .codex).total == 0)
    }

    func testTopSessionsUsd() throws {
        try writeExpiredSession("sA", model: "claude-p", cwd: "/work/demo-app")
        // more wasted tokens, much cheaper model
        try writeClaude("sB", [claudeLine(id: "b1", ago: 3 * 86400, write: 150000, w1h: 0, model: "claude-cheap"),
                               claudeLine(id: "b2", ago: 2 * 86400, write: 150000, w1h: 0, model: "claude-cheap")])
        let r = analyze(prices)
        XCTAssert(r.top[.claude]!.map { $0.id } == ["sB", "sA"])
        let rows = r.topUsd["all"]![.claude]!
        XCTAssert(rows.map { $0.id } == ["sA", "sB"])
        XCTAssert(rows[0].project == "/work/demo-app")
        XCTAssert(rows[0].cause == .expired)
        XCTAssert(rows[0].wasteTokens == 200000)  // expired + the tail write
        XCTAssert(close(rows[0].usdWaste, 1.15))
        XCTAssert(close(rows[0].usdTotal, 2.5))
        XCTAssert(close(rows[1].usdWaste, 150000 * (1.25 - 0.1) / 1e6))
        XCTAssert(rows[0].last == Int(now.timeIntervalSince1970 - 2 * 86400))
        XCTAssert(r.topUsd["today"]![.claude]!.isEmpty)
    }

    func testMenuModelMoneyAndHints() throws {
        try writeExpiredSession("s1")
        let r = analyze(prices)
        let m = MenuModel(r)
        let pm = m.windows["all"]![.claude]!
        XCTAssert(close(pm.usdWaste, 1.15) && close(pm.usdTotal, 2.5))
        XCTAssert(close(pm.pctCost, 46))
        XCTAssert(close(pm.wasteRows[0].usd, 1.15) && close(pm.wasteRows[0].pctCost, 46))
        XCTAssert(pm.wasteRows.map { $0.label } == ["Expired", "Invalidated", "Model switch", "Unread tail", "Compact loop"])
        XCTAssert(pm.wasteRows[0].hint == "Came back after the cache expired. Finish or compact before a long break; start a new session instead of resuming an old one.")
        XCTAssert(pm.wasteRows[1].hint == "Prompt prefix changed mid-session. Avoid editing CLAUDE.md, tools, MCP servers or settings during a session.")
        XCTAssert(pm.wasteRows[2].hint == "Model changed mid-session, so the new model started with an empty cache. Pick the model at the start.")
        XCTAssert(pm.wasteRows[3].hint == "Cache written at the end and never read. Normal for a last turn; many short sessions add up.")
        let s = m.topSessions["all"]![.claude]!
        XCTAssert(s.count == 1)
        XCTAssert(s[0].text == "demo-app  2026-06-13  $1.15 of $2.50 (46.0%)  Cache expired")
        XCTAssert(s[0].hint == pm.wasteRows[0].hint)
        XCTAssert(m.priceNote == "API list prices, not your subscription bill")
        XCTAssert(MenuModel.usd(1234.5) == "$1,234.50")
        XCTAssert(MenuModel.usd(0) == "$0.00")
        XCTAssert(m.title == "$0.00")  // nothing wasted today
        XCTAssert(close(pm.usdWaste, 1.15) && pm.wasteTotal == 200000)
    }

    func testChartThirtyDays() throws {
        try writeExpiredSession("s1")
        let m = MenuModel(analyze(prices))
        let pts = m.chart[.claude]!
        XCTAssert(pts.count == 150)
        XCTAssert(m.days.count == 30 && m.days.first == "2026-05-17" && m.days.last == "2026-06-15")
        XCTAssert(pts.prefix(5).map { $0.category } == Category.waste)
        XCTAssert(pts.prefix(5).allSatisfy { $0.date == "2026-05-17" && $0.usd == 0 })
        let d13 = pts.filter { $0.date == "2026-06-13" }
        XCTAssert(d13.count == 5 && close(d13[0].usd, 1.15) && d13[1].usd == 0)
        XCTAssert(m.chart[.codex]!.count == 150)
    }

    // MARK: chart days across daylight-saving changes

    func chartDaysCheck(tz: String, y: Int, mo: Int, d: Int, h: Int, mi: Int, first: String, last: String) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: tz)!
        let now = cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
        let days = MenuModel.chartDays(now: now.timeIntervalSince1970, calendar: cal)
        XCTAssert(days.count == 30 && Set(days).count == 30)
        XCTAssert(days.first == first && days.last == last)
        XCTAssert(days == days.sorted())
        // consecutive: each date is the day after the previous one
        for (a, b) in zip(days, days.dropFirst()) {
            let da = cal.date(from: DateComponents(year: Int(a.prefix(4)), month: Int(a.dropFirst(5).prefix(2)), day: Int(a.suffix(2))))!
            XCTAssert(cal.date(byAdding: .day, value: 1, to: da) == cal.date(from: DateComponents(year: Int(b.prefix(4)), month: Int(b.dropFirst(5).prefix(2)), day: Int(b.suffix(2)))))
        }
    }

    func testChartDaysAutumnDstChange() throws {
        chartDaysCheck(tz: "Europe/Kyiv", y: 2026, mo: 10, d: 26, h: 23, mi: 30, first: "2026-09-27", last: "2026-10-26")
    }

    func testChartDaysSpringDstChange() throws {
        chartDaysCheck(tz: "Europe/Kyiv", y: 2026, mo: 3, d: 30, h: 0, mi: 30, first: "2026-03-01", last: "2026-03-30")
    }

    func testChartDaysPlainDay() throws {
        chartDaysCheck(tz: "Europe/Kyiv", y: 2026, mo: 6, d: 15, h: 12, mi: 0, first: "2026-05-17", last: "2026-06-15")
    }

    func testChartDaysIgnoreCalendarSystem() throws {
        let tz = TimeZone(identifier: "Europe/Kyiv")!
        var g = Calendar(identifier: .gregorian); g.timeZone = tz
        let now = g.date(from: DateComponents(year: 2026, month: 10, day: 26, hour: 23, minute: 30))!.timeIntervalSince1970
        let want = MenuModel.chartDays(now: now, calendar: g)
        for id in [Calendar.Identifier.buddhist, .japanese, .islamicUmmAlQura, .hebrew] {
            var c = Calendar(identifier: id); c.timeZone = tz
            XCTAssert(MenuModel.chartDays(now: now, calendar: c) == want)
        }
        XCTAssert(want.first == "2026-09-27" && want.last == "2026-10-26")
    }

    // MARK: counts, ids, TTL, legacy Codex, scan stats

    func testWindowCounts() throws {
        try writeExpiredSession("s1")
        let r = analyze(prices)
        XCTAssertEqual(r.totals("all", .claude).count(.expired), 1)
        XCTAssertEqual(r.totals("7d", .claude).count(.expired), 1)
        XCTAssertEqual(r.totals("today", .claude).count(.expired), 0)
        XCTAssertEqual(r.totals("all", .claude).count(.invalidated), 0)
        let w = try XCTUnwrap(r.totals("all", .claude).json(money: false)["n_expired"] as? Int)
        XCTAssertEqual(w, 1)
        // cold starts and unread tails are not misses: no count for them
        XCTAssertNil(r.totals("all", .claude).json(money: false)["n_cold_start"])
        XCTAssertNil(r.totals("all", .claude).json(money: false)["n_unread_tail_write"])
    }

    func testClaudeMissingIdsNotMerged() throws {
        let a = claudeLine(id: nil, ago: 300, write: 50000)
        try writeClaude("s1", [a, a])
        try writeClaude("s2", [a])
        XCTAssertEqual(analyze().claude.inputTotal, 3 * 50000)
    }

    func testCodexMissingIdsNotMerged() throws {
        let a = codexLine(resp: nil, ago: 300, input: 10000, cached: 0)
        try writeCodex("a", [a, a])
        try writeCodex("b", [a])
        XCTAssertEqual(analyze().codex.inputTotal, 3 * 10000)
    }

    func testEmptyIdsNotMerged() throws {
        // an empty id is no id: identical lines are not merged
        let a = claudeLine(id: "x", ago: 300, write: 50000).replacingOccurrences(of: "\"id\":\"msg-x\"", with: "\"id\":\"\"")
        try writeClaude("s1", [a, a])
        try writeClaude("s2", [a])
        XCTAssertEqual(analyze().claude.inputTotal, 3 * 50000)
        let c = codexLine(resp: "x", ago: 300, input: 10000, cached: 0).replacingOccurrences(of: "\"response_id\":\"x\"", with: "\"response_id\":\"\"")
        try writeCodex("a", [c, c])
        try writeCodex("b", [c])
        XCTAssertEqual(analyze().codex.inputTotal, 3 * 10000)
    }

    func testClaudeNoSplitDefaultsTo5m() throws {
        // no 5m/1h split: the cache lives 300 s, so 600 s later it is expired
        try writeClaude("s1", [claudeLine(id: "1", ago: 1000, write: 100000, split: false),
                               claudeLine(id: "2", ago: 400, write: 100000, split: false)])
        var r = analyze()
        XCTAssertEqual(r.claude[.expired], 100000)
        XCTAssertEqual(r.claude[.invalidated], 0)
        // a 1h write keeps it alive for 3600 s: the same gap is only an invalidation
        try writeClaude("s1", [claudeLine(id: "1", ago: 1000, write: 100000, w1h: 100000),
                               claudeLine(id: "2", ago: 400, write: 100000, w1h: 100000)])
        r = analyze()
        XCTAssertEqual(r.claude[.expired], 0)
        XCTAssertEqual(r.claude[.invalidated], 100000)
    }

    func testCodexLegacyTokenCount() throws {
        let meta = "{\"timestamp\":\"\(iso(8000))\",\"type\":\"session_meta\",\"payload\":{\"id\":\"legacy-1\",\"cwd\":\"/work/demo-app\"}}"
        let ctx = "{\"timestamp\":\"\(iso(8000))\",\"type\":\"turn_context\",\"payload\":{\"model\":\"gpt-p\"}}"
        let nullInfo = "{\"timestamp\":\"\(iso(7000))\",\"type\":\"event_msg\",\"payload\":{\"type\":\"token_count\",\"info\":null}}"
        try writeCodex("rollout-legacy", [meta, ctx, nullInfo,
                                          legacyCount(ago: 6000, total: 50000, input: 50000, cached: 0),
                                          legacyCount(ago: 5999, total: 50000, input: 50000, cached: 0),  // same total: not a new request
                                          legacyCount(ago: 5900, total: 101000, input: 51000, cached: 50000),
                                          legacyCount(ago: 2300, total: 153000, input: 52000, cached: 0)])  // 1 h later, cache gone
        let r = analyze(prices)
        XCTAssertEqual(r.codex.inputTotal, 50000 + 51000 + 52000)
        XCTAssertEqual(r.codex[.expired], 51000)
        XCTAssertEqual(r.codex.count(.expired), 1)
        XCTAssertEqual(r.scan.codexLegacy, 1)
        XCTAssertEqual(r.scan.codexSkipped, 0)
    }

    func testScanStats() throws {
        let good = claudeLine(id: "1", ago: 300, write: 1000)
        try writeClaude("s1", [good, "{\"type\":\"assistant\",\"usage\": broken", "{\"type\":\"user\"}"])
        try writeClaude("s2", [claudeLine(id: "2", ago: 200, write: 1000)])
        try writeCodex("a", [codexLine(resp: "r1", ago: 300, input: 1000, cached: 0), "{\"type\":\"token_usage_record\" nope"])
        let r = analyze()
        XCTAssertEqual(r.scan.claudeFiles, 2)
        XCTAssertEqual(r.scan.claudeSkipped, 1)
        XCTAssertEqual(r.scan.codexFiles, 1)
        XCTAssertEqual(r.scan.codexSkipped, 1)
        XCTAssertEqual(r.scan.codexLegacy, 0)
    }

    func testLegacyCountAndMalformedRecordSkip() throws {
        // only a malformed record: counted as skipped, and not an old-format file
        try writeCodex("bad", ["{\"type\":\"token_usage_record\" nope"])
        // no token events at all: not an old-format file either
        try writeCodex("empty", ["{\"type\":\"session_meta\",\"payload\":{\"id\":\"t\"}}"])
        let r = analyze()
        XCTAssertEqual(r.scan.codexFiles, 2)
        XCTAssertEqual(r.scan.codexSkipped, 1)
        XCTAssertEqual(r.scan.codexLegacy, 0)
    }

    // MARK: rule order

    func testRuleOrderModelSwitchBeatsCompactLoop() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 900, write: 100000, model: "claude-p"),
                               compactLine(ago: 800, trigger: "auto"),
                               claudeLine(id: "2", ago: 798, write: 100000, model: "claude-cheap")])
        let r = analyze(prices)
        XCTAssertEqual(r.claude[.modelSwitch], 100000)
        XCTAssertEqual(r.claude[.compactLoop], 0)
    }

    func testRuleOrderCompactLoopBeatsExpired() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 9000, write: 100000, model: "claude-p"),
                               compactLine(ago: 1800, trigger: "auto"),
                               claudeLine(id: "2", ago: 1798, write: 100000, model: "claude-p")])  // gap 7200 s, far past the TTL
        let r = analyze(prices)
        XCTAssertEqual(r.claude[.compactLoop], 100000)
        XCTAssertEqual(r.claude[.expired], 0)
    }

    // MARK: menu, log folders, categories, index

    func testMenuShowsUnpricedModels() throws {
        try writeClaude("s1", [claudeLine(id: "1", ago: 300, write: 1000, model: "claude-mystery")])
        var p = Prices.builtin
        p.set(.claude, "claude-p", ["in": 10])
        let m = MenuModel(analyze(p))
        XCTAssertEqual(m.unpricedModels, ["claude:claude-mystery"])
        XCTAssertEqual(m.pricesAsOf, "2026-12-22")
    }

    func testLogDirsConfigurable() throws {
        let saved = (ProcessInfo.processInfo.environment["RARAKU_CLAUDE_DIR"], ProcessInfo.processInfo.environment["RARAKU_CODEX_DIR"])
        defer {
            if let v = saved.0 { setenv("RARAKU_CLAUDE_DIR", v, 1) } else { unsetenv("RARAKU_CLAUDE_DIR") }
            if let v = saved.1 { setenv("RARAKU_CODEX_DIR", v, 1) } else { unsetenv("RARAKU_CODEX_DIR") }
        }
        unsetenv("RARAKU_CLAUDE_DIR"); unsetenv("RARAKU_CODEX_DIR")
        let usual = AnalyzerConfig.standard()
        XCTAssertTrue(usual.claudeRoot.hasSuffix("/.claude/projects"))
        XCTAssertEqual(usual.codexRoots.map { ($0 as NSString).lastPathComponent }, ["sessions", "archived_sessions"])
        // environment
        setenv("RARAKU_CLAUDE_DIR", "/env/claude", 1); setenv("RARAKU_CODEX_DIR", "/env/codex", 1)
        let env = AnalyzerConfig.standard()
        XCTAssertEqual(env.claudeRoot, "/env/claude")
        XCTAssertEqual(env.codexRoots, ["/env/codex"])
        // flags win over the environment
        let flags = AnalyzerConfig.standard(claudeDir: claudeRoot, codexDir: codexRoot)
        XCTAssertEqual(flags.claudeRoot, claudeRoot)
        XCTAssertEqual(flags.codexRoots, [codexRoot])
        try writeClaude("s1", [claudeLine(id: "1", ago: 300, write: 1000)])
        var cfg = flags
        cfg.indexPath = nil
        XCTAssertEqual(Analyzer.run(cfg).claude.inputTotal, 1000)
    }

    func testCategoryTableComplete() {
        XCTAssertEqual(Category.count, Category.allCases.count)
        XCTAssertEqual(Set(Category.allCases.map { $0.rawValue }).count, Category.allCases.count)
        for (i, c) in Category.allCases.enumerated() {
            XCTAssertEqual(c.index, i, c.rawValue)
            XCTAssertFalse(c.label.isEmpty, c.rawValue)
            XCTAssertFalse(c.causeLabel.isEmpty, c.rawValue)
            XCTAssertFalse(c.hint.isEmpty, c.rawValue)
            XCTAssertTrue(c.colorHex > 0 && c.colorHex <= 0xFFFFFF, c.rawValue)
        }
        XCTAssertEqual(Category.waste, [.expired, .invalidated, .modelSwitch, .unreadTailWrite, .compactLoop])
        XCTAssertEqual(Category.allCases.filter { $0.isMiss }, [.expired, .invalidated, .modelSwitch, .compactLoop, .compaction])
        XCTAssertEqual(Provider.allCases.map { $0.index }, [0, 1])
    }

    func sampleEntry() -> FileEntry {
        var e = FileEntry(path: "/work/demo-app/a.jsonl", size: 123, mtime: 456, isCodex: true)
        var r = Req(); r.keyA = 7; r.keyB = 8; r.t = 1.5; r.read = 10; r.write = 20; r.total = 30; r.fresh = 40; r.out = 50
        r.model = 1; r.cwd = 0; r.chain = 2; r.n = 3; r.fast = 1
        e.reqs = [r, r]; e.models = ["m1", "m2"]; e.cwds = ["/work/demo-app"]; e.threads = ["t1", "t2", "t3"]
        e.compacts = [10.5, 20.5]; e.skipped = 4; e.legacy = true
        return e
    }

    func testIndexRoundTrip() throws {
        let path = dir.path + "/index"
        let e = sampleEntry()
        saveIndex([e], to: path)
        let back = try XCTUnwrap(loadIndex(from: path)[e.path])
        XCTAssertEqual(back.size, 123); XCTAssertEqual(back.mtime, 456); XCTAssertTrue(back.isCodex)
        XCTAssertEqual(back.models, e.models); XCTAssertEqual(back.cwds, e.cwds); XCTAssertEqual(back.threads, e.threads)
        XCTAssertEqual(back.compacts, e.compacts)
        XCTAssertEqual(back.skipped, 4); XCTAssertTrue(back.legacy)
        XCTAssertEqual(back.reqs.count, 2)
        XCTAssertEqual(back.reqs[1].keyA, 7); XCTAssertEqual(back.reqs[1].t, 1.5); XCTAssertEqual(back.reqs[1].write, 20)
        XCTAssertEqual(back.reqs[1].chain, 2); XCTAssertEqual(back.reqs[1].fast, 1)
    }

    func testIndexRejectsOldVersion() throws {
        let path = dir.path + "/index"
        saveIndex([sampleEntry()], to: path)
        XCTAssertEqual(loadIndex(from: path).count, 1)
        // word 1 of the header is the parser version, word 2 the size of one request
        func patch(word: Int, to value: UInt32) throws {
            var d = try Data(contentsOf: URL(fileURLWithPath: path))
            var v = value
            withUnsafeBytes(of: &v) { d.replaceSubrange(word * 4..<word * 4 + 4, with: $0) }
            try d.write(to: URL(fileURLWithPath: path))
        }
        try patch(word: 1, to: indexVersion - 1)
        XCTAssertTrue(loadIndex(from: path).isEmpty)
        saveIndex([sampleEntry()], to: path)
        try patch(word: 2, to: UInt32(MemoryLayout<Req>.stride) + 8)
        XCTAssertTrue(loadIndex(from: path).isEmpty)
        saveIndex([sampleEntry()], to: path)
        try patch(word: 0, to: 0)
        XCTAssertTrue(loadIndex(from: path).isEmpty)
    }
}
