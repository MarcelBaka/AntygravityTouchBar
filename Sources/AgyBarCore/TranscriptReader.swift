import Foundation

/// Optional read-only reader for Antigravity's undocumented `transcript.jsonl` format.
/// Disabled by default — only invoked if the user explicitly places the `Session Tokens*` widget.
public final class TranscriptReader {
    private struct Entry {
        var offset: UInt64 = 0
        var tokens: TokenSnapshot?
    }

    private var cache: [String: Entry] = [:]
    private static let marker = Data("PLANNER_RESPONSE".utf8)
    private static let maxRead: UInt64 = 4 << 20

    public init() {}

    public func prune(keeping activePaths: Set<String>) {
        cache = cache.filter { activePaths.contains($0.key) }
    }

    public func tokens(path: String) -> TokenSnapshot? {
        guard !path.isEmpty, !(path as NSString).pathComponents.contains("..") else {
            return nil
        }
        var entry = cache[path] ?? Entry()
        guard let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.uint64Value else {
            return entry.tokens
        }
        if size < entry.offset { entry = Entry() }
        guard size > entry.offset, let handle = FileHandle(forReadingAtPath: path) else {
            return entry.tokens
        }
        defer { try? handle.close() }

        let start = size - entry.offset > Self.maxRead ? size - Self.maxRead : entry.offset
        try? handle.seek(toOffset: start)
        let data: Data?
        if #available(macOS 10.15.4, *) {
            data = try? handle.read(upToCount: Int(size - start))
        } else {
            data = handle.readData(ofLength: Int(size - start))
        }
        guard let data, !data.isEmpty,
              let lastNewline = data.lastIndex(of: UInt8(ascii: "\n")) else {
            return entry.tokens
        }
        let complete = data[data.startIndex...lastNewline]
        var searchFrom = complete.startIndex
        while let r = complete.range(of: Self.marker, in: searchFrom..<complete.endIndex) {
            let lineStart = complete[..<r.lowerBound].lastIndex(of: UInt8(ascii: "\n")).map { $0 + 1 } ?? complete.startIndex
            let lineEnd = complete[r.upperBound...].firstIndex(of: UInt8(ascii: "\n")) ?? complete.endIndex
            if let obj = try? JSONSerialization.jsonObject(with: complete[lineStart..<lineEnd]) as? [String: Any],
               (obj["type"] as? String) == "PLANNER_RESPONSE",
               let inp = (obj["input_tokens"] as? NSNumber)?.intValue,
               let out = (obj["output_tokens"] as? NSNumber)?.intValue {
                let cacheRead = (obj["cache_read_tokens"] as? NSNumber)?.intValue ?? 0
                entry.tokens = TokenSnapshot(inputTokens: inp, outputTokens: out, cacheReadTokens: cacheRead)
            }
            searchFrom = lineEnd
        }
        entry.offset = start + UInt64(complete.count)
        cache[path] = entry
        return entry.tokens
    }
}
