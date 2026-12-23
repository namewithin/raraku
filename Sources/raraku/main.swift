import RarakuCore
import Foundation

let usage = """
usage: raraku --json [--prices FILE] [--claude-dir DIR] [--codex-dir DIR]
       raraku --version

Prints the cache-waste analysis of your Claude Code and Codex logs as JSON.
Environment: RARAKU_PRICES, RARAKU_CLAUDE_DIR, RARAKU_CODEX_DIR (a flag wins over its variable).

"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n" + usage).utf8))
    exit(2)
}

var args = Array(CommandLine.arguments.dropFirst())
var json = false
var prices: String?, claudeDir: String?, codexDir: String?

/// The value after a flag, or a usage error.
func value(_ flag: String) -> String {
    guard !args.isEmpty else { fail("\(flag) needs a value") }
    return args.removeFirst()
}

while !args.isEmpty {
    let a = args.removeFirst()
    switch a {
    case "--version": print("raraku \(rarakuVersion)"); exit(0)
    case "--help", "-h": print(usage, terminator: ""); exit(0)
    case "--json": json = true
    case "--prices": prices = value(a)
    case "--claude-dir": claudeDir = value(a)
    case "--codex-dir": codexDir = value(a)
    default: fail("unknown argument: \(a)")
    }
}
guard json else { fail("--json is required") }

let result = Analyzer.run(.standard(claudeDir: claudeDir, codexDir: codexDir, pricesPath: prices))
do {
    FileHandle.standardOutput.write(try jsonData(result.json))
    FileHandle.standardOutput.write(Data("\n".utf8))
} catch {
    fail("cannot write JSON: \(error)")
}
