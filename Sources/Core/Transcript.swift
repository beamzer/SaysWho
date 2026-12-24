import Foundation

// MARK: - Model

/// One speaker turn from the transcript.
struct Segment: Identifiable, Hashable {
    let id: Int
    let label: String        // original speaker label, e.g. "SPEAKER_01"
    let text: String
    var start: Double        // seconds
    var end: Double          // seconds
}

extension Array where Element == Segment {
    /// The turn being spoken at `time`: the last one that has started. In a pause between two turns that is still
    /// the previous one; before the first turn it is `nil`. Expects the turns in order of start time.
    func turn(at time: Double) -> Segment? {
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if self[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        return low > 0 ? self[low - 1] : nil
    }
}

/// Supported VoxScriber output formats, in order of preference as the source of timestamps.
enum TranscriptFormat: String, CaseIterable {
    case json, srt, vtt, txt, md

    var hasTimestamps: Bool { self != .md }

    /// Pattern whose group 1 is exactly the speaker label (at the position where it must be replaced).
    var labelPattern: String {
        switch self {
        case .md:   return #"(?m)^\*\*(.+?):\*\*"#
        case .txt:  return #"(?m)^\[\d+:\d{2}\] (.+?): "#
        case .srt:  return #"(?m)^\[([^\]\n]+)\] "#
        case .vtt:  return #"<v ([^>\n]+)>"#
        case .json: return #""speaker"\s*:\s*"((?:[^"\\]|\\.)*)""#
        }
    }
}

enum TranscriptError: LocalizedError {
    case unsupported(String)
    case noSegments(String)

    var errorDescription: String? {
        switch self {
        case .unsupported(let f): return String(localized: "Unsupported file type: \(f)")
        case .noSegments(let f): return String(localized: "No speaker turns found in \(f). Is this a VoxScriber transcript?")
        }
    }
}

// MARK: - Parsing

enum TranscriptParser {

    static func parse(_ text: String, format: TranscriptFormat) -> [Segment] {
        switch format {
        case .json: return parseJSON(text)
        case .srt:  return parseSRT(text)
        case .vtt:  return parseVTT(text)
        case .txt:  return parseTXT(text)
        case .md:   return parseMD(text)
        }
    }

    static func parseJSON(_ text: String) -> [Segment] {
        guard let data = text.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let segs = root["segments"] as? [[String: Any]] else { return [] }
        var out: [Segment] = []
        for s in segs {
            guard let label = s["speaker"] as? String else { continue }
            let start = (s["start"] as? NSNumber)?.doubleValue ?? 0
            let end = (s["end"] as? NSNumber)?.doubleValue ?? start
            let t = (s["text"] as? String) ?? ""
            out.append(Segment(id: out.count, label: label, text: t, start: start, end: end))
        }
        return out
    }

    static func parseMD(_ text: String) -> [Segment] {
        let re = try! NSRegularExpression(pattern: #"(?m)^\*\*(.+?):\*\* ?(.*)$"#)
        let ns = text as NSString
        var out: [Segment] = []
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let label = ns.substring(with: m.range(at: 1))
            let body = ns.substring(with: m.range(at: 2))
            out.append(Segment(id: out.count, label: label, text: body, start: 0, end: 0))
        }
        return out
    }

    static func parseTXT(_ text: String) -> [Segment] {
        let re = try! NSRegularExpression(pattern: #"(?m)^\[(\d+):(\d{2})\] (.+?): (.*)$"#)
        let ns = text as NSString
        var out: [Segment] = []
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let min = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let sec = Double(ns.substring(with: m.range(at: 2))) ?? 0
            out.append(Segment(id: out.count,
                               label: ns.substring(with: m.range(at: 3)),
                               text: ns.substring(with: m.range(at: 4)),
                               start: min * 60 + sec, end: 0))
        }
        // TXT only has start times; a turn ends where the next one starts.
        for i in out.indices {
            out[i].end = i + 1 < out.count ? max(out[i].start + 1, out[i + 1].start) : out[i].start + 15
        }
        return out
    }

    /// Shared parser for SRT and VTT: blocks with a timing line followed by text.
    private static func parseCues(_ text: String, labelRegex: NSRegularExpression) -> [Segment] {
        let timeRe = try! NSRegularExpression(
            pattern: #"(\d+):(\d{2}):(\d{2})[,.](\d{3})\s*-->\s*(\d+):(\d{2}):(\d{2})[,.](\d{3})"#)
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var out: [Segment] = []
        var i = 0
        while i < lines.count {
            let line = lines[i]
            let ns = line as NSString
            if let m = timeRe.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                func num(_ g: Int) -> Double { Double(ns.substring(with: m.range(at: g))) ?? 0 }
                let start = num(1) * 3600 + num(2) * 60 + num(3) + num(4) / 1000
                let end = num(5) * 3600 + num(6) * 60 + num(7) + num(8) / 1000
                var body: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                    body.append(lines[i]); i += 1
                }
                let joined = body.joined(separator: " ")
                let jns = joined as NSString
                if let lm = labelRegex.firstMatch(in: joined, range: NSRange(location: 0, length: jns.length)) {
                    let label = jns.substring(with: lm.range(at: 1))
                    let rest = jns.substring(from: lm.range.location + lm.range.length)
                    out.append(Segment(id: out.count, label: label, text: rest, start: start, end: end))
                }
            } else {
                i += 1
            }
        }
        return out
    }

    static func parseSRT(_ text: String) -> [Segment] {
        parseCues(text, labelRegex: try! NSRegularExpression(pattern: #"^\[([^\]]+)\] ?"#))
    }

    static func parseVTT(_ text: String) -> [Segment] {
        parseCues(text, labelRegex: try! NSRegularExpression(pattern: #"^<v ([^>]+)>"#))
    }
}

// MARK: - Applying names

enum SpeakerRenamer {

    /// Replaces every speaker label in `text` according to `mapping` (label → new name).
    /// Labels without a (non-empty) new name stay as they are. Only speaker positions are
    /// changed; the spoken text itself is never touched.
    static func apply(_ mapping: [String: String], to text: String, format: TranscriptFormat) -> String {
        let clean = mapping.compactMapValues { v -> String? in
            let t = v.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : t
        }
        var result = replaceLabels(in: text, pattern: format.labelPattern, mapping: clean, json: format == .json)
        if format == .json {
            result = rewriteJSONSpeakerList(result, mapping: clean)
        }
        return result
    }

    private static func replaceLabels(in text: String, pattern: String, mapping: [String: String], json: Bool) -> String {
        guard !mapping.isEmpty, let re = try? NSRegularExpression(pattern: pattern) else { return text }
        let out = NSMutableString(string: text)
        let matches = re.matches(in: text, range: NSRange(location: 0, length: out.length))
        for m in matches.reversed() {
            let r = m.range(at: 1)
            let raw = out.substring(with: r)
            let label = json ? jsonUnescape(raw) : raw
            if let name = mapping[label] {
                out.replaceCharacters(in: r, with: json ? jsonEscape(name) : sanitize(name))
            }
        }
        return out as String
    }

    /// Rewrites the top-level "speakers": [...] list in VoxScriber JSON.
    private static func rewriteJSONSpeakerList(_ text: String, mapping: [String: String]) -> String {
        guard !mapping.isEmpty,
              let re = try? NSRegularExpression(pattern: #""speakers"\s*:\s*\[([^\]]*)\]"#) else { return text }
        let ns = text as NSString
        guard let m = re.matches(in: text, range: NSRange(location: 0, length: ns.length)).last else { return text }
        let inner = ns.substring(with: m.range(at: 1))
        let strRe = try! NSRegularExpression(pattern: #""((?:[^"\\]|\\.)*)""#)
        let ins = inner as NSString
        var names: [String] = []
        for sm in strRe.matches(in: inner, range: NSRange(location: 0, length: ins.length)) {
            let label = jsonUnescape(ins.substring(with: sm.range(at: 1)))
            let mapped = mapping[label] ?? label
            if !names.contains(mapped) { names.append(mapped) }
        }
        let list = names.isEmpty ? "[]"
            : "[\n" + names.map { "    \"\(jsonEscape($0))\"" }.joined(separator: ",\n") + "\n  ]"
        return ns.replacingCharacters(in: m.range, with: "\"speakers\": " + list)
    }

    /// Names go on one line; line breaks and the formats' delimiter characters are removed.
    static func sanitize(_ name: String) -> String {
        name.replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "]", with: ")")
            .replacingOccurrences(of: "[", with: "(")
            .replacingOccurrences(of: ">", with: "")
            .replacingOccurrences(of: "<", with: "")
            .replacingOccurrences(of: ":", with: "")
    }

    static func jsonEscape(_ s: String) -> String {
        let clean = sanitize(s)
        guard let data = try? JSONSerialization.data(withJSONObject: [clean], options: [.withoutEscapingSlashes]),
              var str = String(data: data, encoding: .utf8) else { return clean }
        // ["..."] → ...
        str.removeFirst(2); str.removeLast(2)
        return str
    }

    static func jsonUnescape(_ s: String) -> String {
        guard let data = "[\"\(s)\"]".data(using: .utf8),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [String],
              let first = arr.first else { return s }
        return first
    }
}
