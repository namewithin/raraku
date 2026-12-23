import Foundation

/// The two log sources.
public enum Provider: String, CaseIterable {
    case claude, codex

    var index: Int { self == .claude ? 0 : 1 }
}

/// Everything a cache problem (or a normal cache event) is sorted into. Raw values are the JSON keys.
public enum Category: String, CaseIterable {
    case expired, invalidated
    case modelSwitch = "model_switch"
    case unreadTailWrite = "unread_tail_write"
    case compactLoop = "compact_loop"
    case compaction
    case coldStart = "cold_start"

    /// Position in the per-category arrays.
    var index: Int {
        switch self {
        case .expired: return 0
        case .invalidated: return 1
        case .modelSwitch: return 2
        case .unreadTailWrite: return 3
        case .compactLoop: return 4
        case .compaction: return 5
        case .coldStart: return 6
        }
    }

    static let count = allCases.count

    /// Categories that cost money for no good reason. `compaction` and `cold_start` are information only.
    public static let waste = allCases.filter { $0.info.isWaste }
    private static let wasteMask = allCases.map { $0.info.isWaste }

    /// Losses found by comparing a request with the one before it (the others are counted at chain ends).
    var isMiss: Bool { self != .unreadTailWrite && self != .coldStart }

    public var label: String { info.label }
    /// Short name used on the session list.
    public var causeLabel: String { info.causeLabel }
    public var hint: String { info.hint }
    public var colorHex: UInt32 { info.colorHex }
    public var isWaste: Bool { Self.wasteMask[index] }

    /// The one table of texts, colours and the waste flag.
    var info: CategoryInfo {
        switch self {
        case .expired:
            return CategoryInfo(label: "Expired", causeLabel: "Cache expired", colorHex: 0xE4572E, isWaste: true,
                hint: "Came back after the cache expired. Finish or compact before a long break; start a new session instead of resuming an old one.")
        case .invalidated:
            return CategoryInfo(label: "Invalidated", causeLabel: "Prefix changed", colorHex: 0x4C78A8, isWaste: true,
                hint: "Prompt prefix changed mid-session. Avoid editing CLAUDE.md, tools, MCP servers or settings during a session.")
        case .modelSwitch:
            return CategoryInfo(label: "Model switch", causeLabel: "Model switch", colorHex: 0xF2B701, isWaste: true,
                hint: "Model changed mid-session, so the new model started with an empty cache. Pick the model at the start.")
        case .unreadTailWrite:
            return CategoryInfo(label: "Unread tail", causeLabel: "Unread tail", colorHex: 0x8E6C8A, isWaste: true,
                hint: "Cache written at the end and never read. Normal for a last turn; many short sessions add up.")
        case .compactLoop:
            return CategoryInfo(label: "Compact loop", causeLabel: "Compact loop", colorHex: 0x54A24B, isWaste: true,
                hint: "Auto-compact left the prompt near the limit, so it was written to cache again and compacts again soon. Start a fresh session; trim MCP servers, tools and CLAUDE.md.")
        case .compaction:
            return CategoryInfo(label: "Compaction", causeLabel: "Compaction", colorHex: 0x9AA0A6, isWaste: false,
                hint: "Prompt shrank on purpose (context compacted). Not waste.")
        case .coldStart:
            return CategoryInfo(label: "Cold starts", causeLabel: "Cold start", colorHex: 0xC7CBD1, isWaste: false,
                hint: "First request of a chain has no cache to read. Not waste.")
        }
    }
}

struct CategoryInfo {
    var label: String
    var causeLabel: String
    var colorHex: UInt32
    var isWaste: Bool
    var hint: String
}
