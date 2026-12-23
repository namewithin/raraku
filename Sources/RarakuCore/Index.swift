import Foundation

/// Lists *.jsonl files in the same order as Python's glob('root/**/*.jsonl', recursive=True):
/// files of a directory first (readdir order), then each sub-directory in turn. Hidden names are skipped.
func listJSONL(root: String) -> [String] {
    var out: [String] = []
    func entries(_ dir: String) -> [String] {
        guard let d = opendir(dir) else { return [] }
        defer { closedir(d) }
        var names: [String] = []
        while let e = readdir(d) {
            let name = withUnsafePointer(to: &e.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(e.pointee.d_namlen) + 1) { String(cString: $0) }
            }
            if !name.hasPrefix(".") { names.append(name) }
        }
        return names
    }
    func walk(_ dir: String) {
        let names = entries(dir)
        var dirs: [String] = []
        for n in names {
            let p = dir + "/" + n
            var st = stat()
            let isDir = stat(p, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
            if isDir { dirs.append(p) } else if n.hasSuffix(".jsonl") { out.append(p) }
        }
        for d in dirs { walk(d) }
    }
    walk(root)
    return out
}

func statFile(_ path: String) -> (size: Int64, mtime: Int64)? {
    var st = stat()
    guard stat(path, &st) == 0 else { return nil }
    return (Int64(st.st_size), Int64(st.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(st.st_mtimespec.tv_nsec))
}

// MARK: binary index

private let magic: UInt32 = 0x52524b31
/// Change this when the parsing rules or the stored fields change, so old indexes are thrown away and rebuilt.
let indexVersion: UInt32 = 3

private struct Writer {
    var d = Data()
    mutating func u32(_ v: UInt32) { var x = v; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
    mutating func u64(_ v: UInt64) { var x = v; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
    mutating func str(_ s: String) { let b = Array(s.utf8); u32(UInt32(b.count)); d.append(contentsOf: b) }
}

private struct Reader {
    let p: UnsafeRawBufferPointer
    var off = 0
    var ok = true
    mutating func u32() -> UInt32 {
        guard off + 4 <= p.count else { ok = false; return 0 }
        defer { off += 4 }; return p.loadUnaligned(fromByteOffset: off, as: UInt32.self)
    }
    mutating func u64() -> UInt64 {
        guard off + 8 <= p.count else { ok = false; return 0 }
        defer { off += 8 }; return p.loadUnaligned(fromByteOffset: off, as: UInt64.self)
    }
    mutating func str() -> String {
        let n = Int(u32())
        guard ok, off + n <= p.count else { ok = false; return "" }
        defer { off += n }
        return String(decoding: UnsafeRawBufferPointer(rebasing: p[off..<(off + n)]), as: UTF8.self)
    }
}

func saveIndex(_ files: [FileEntry], to path: String) {
    var w = Writer()
    w.u32(magic); w.u32(indexVersion); w.u32(UInt32(MemoryLayout<Req>.stride)); w.u32(UInt32(files.count))
    for f in files {
        w.str(f.path); w.u64(UInt64(bitPattern: f.size)); w.u64(UInt64(bitPattern: f.mtime))
        w.u32(f.isCodex ? 1 : 0); w.u32(UInt32(f.skipped)); w.u32(f.legacy ? 1 : 0)
        w.u32(UInt32(f.models.count)); for m in f.models { w.str(m) }
        w.u32(UInt32(f.cwds.count)); for c in f.cwds { w.str(c) }
        w.u32(UInt32(f.threads.count)); for t in f.threads { w.str(t) }
        w.u32(UInt32(f.compacts.count)); for c in f.compacts { w.u64(c.bitPattern) }
        w.u32(UInt32(f.reqs.count))
        f.reqs.withUnsafeBytes { w.d.append(contentsOf: $0) }
    }
    let url = URL(fileURLWithPath: path)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? w.d.write(to: url, options: .atomic)
}

func loadIndex(from path: String) -> [String: FileEntry] {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped) else { return [:] }
    var result: [String: FileEntry] = [:]
    let good = data.withUnsafeBytes { raw -> Bool in
        var r = Reader(p: raw)
        guard r.u32() == magic, r.u32() == indexVersion, r.u32() == UInt32(MemoryLayout<Req>.stride) else { return false }
        let count = Int(r.u32())
        for _ in 0..<count {
            var f = FileEntry(path: r.str(), size: Int64(bitPattern: r.u64()), mtime: Int64(bitPattern: r.u64()), isCodex: r.u32() == 1)
            f.skipped = Int(r.u32()); f.legacy = r.u32() == 1
            let mc = Int(r.u32())
            guard r.ok, mc <= raw.count else { return false }
            for _ in 0..<mc { f.models.append(r.str()) }
            let cc = Int(r.u32())
            guard r.ok, cc <= raw.count else { return false }
            for _ in 0..<cc { f.cwds.append(r.str()) }
            let tc = Int(r.u32())
            guard r.ok, tc <= raw.count else { return false }
            for _ in 0..<tc { f.threads.append(r.str()) }
            let kc = Int(r.u32())
            guard r.ok, kc <= raw.count else { return false }
            for _ in 0..<kc { f.compacts.append(Double(bitPattern: r.u64())) }
            let n = Int(r.u32())
            let bytes = n * MemoryLayout<Req>.stride
            guard r.ok, n >= 0, r.off + bytes <= raw.count else { return false }
            guard let base = raw.baseAddress else { return false }
            let src = base + r.off
            f.reqs = [Req](unsafeUninitializedCapacity: n) { buf, c in
                if n > 0, let dst = buf.baseAddress { memcpy(dst, src, bytes) }
                c = n
            }
            r.off += bytes
            result[f.path] = f
        }
        return r.ok
    }
    return good ? result : [:]
}

/// Lists files, reuses unchanged entries from the index, parses the rest in parallel, saves the index.
/// Returns Claude entries first (glob order), then Codex entries.
func scanFiles(claudeRoot: String, codexRoots: [String], indexPath: String?) -> [FileEntry] {
    var wanted: [(path: String, codex: Bool)] = listJSONL(root: claudeRoot).map { ($0, false) }
    for root in codexRoots { wanted += listJSONL(root: root).map { ($0, true) } }
    let old = indexPath.map(loadIndex(from:)) ?? [:]
    var entries = [FileEntry?](repeating: nil, count: wanted.count)
    var todo: [(i: Int, size: Int64, mtime: Int64)] = []
    var changed = old.count != wanted.count
    for (i, w) in wanted.enumerated() {
        guard let st = statFile(w.path) else { changed = true; continue }
        if let e = old[w.path], e.size == st.size, e.mtime == st.mtime, e.isCodex == w.codex { entries[i] = e }
        else { todo.append((i, st.size, st.mtime)); changed = true }
    }
    let lock = NSLock()
    DispatchQueue.concurrentPerform(iterations: todo.count) { k in
        let (i, size, mtime) = todo[k]
        let w = wanted[i]
        var e = FileEntry(path: w.path, size: size, mtime: mtime, isCodex: w.codex)
        if w.codex { parseCodex(path: w.path, into: &e) } else { parseClaude(path: w.path, into: &e) }
        lock.lock(); entries[i] = e; lock.unlock()
    }
    let result = entries.compactMap { $0 }
    if let indexPath, changed { saveIndex(result, to: indexPath) }
    return result
}
