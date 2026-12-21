import Foundation

/// All VoxScriber files that belong to one recording (same file name, different extensions),
/// plus the audio file and the assigned names.
final class TranscriptProject {

    static let audioExtensions = ["m4a", "mp3", "wav", "aac", "flac", "aif", "aiff", "caf", "mp4", "mov", "m4v", "ogg", "opus"]
    /// Backups of the untouched VoxScriber output are stored as `<file>.original`.
    static let backupSuffix = "original"
    /// Suffixes written by earlier (Dutch-only) versions; still recognised so existing backups keep working.
    static let legacyBackupSuffixes = ["origineel"]
    static let sidecarSuffix = "speakers.json"
    static let legacySidecarSuffixes = ["sprekers.json"]

    let directory: URL
    let stem: String
    /// Current transcript files per format.
    private(set) var files: [TranscriptFormat: URL] = [:]
    /// Format the segments (and timestamps) come from.
    private(set) var timingFormat: TranscriptFormat = .md
    private(set) var segments: [Segment] = []
    /// Speaker labels in order of first appearance.
    private(set) var labels: [String] = []
    var names: [String: String] = [:]
    var audioURL: URL?

    var timingsAreEstimated: Bool { !timingFormat.hasTimestamps }
    /// TXT only has whole seconds (rounded down): the real start lies in [t, t+1).
    var timingsAreCoarse: Bool { timingFormat == .txt }
    /// Formats present now, e.g. to produce the same kinds of files when transcribing again.
    var presentFormats: [TranscriptFormat] { TranscriptFormat.allCases.filter { files[$0] != nil } }
    var sidecarURL: URL { directory.appendingPathComponent(stem + "." + Self.sidecarSuffix) }
    private var legacySidecarURLs: [URL] {
        Self.legacySidecarSuffixes.map { directory.appendingPathComponent(stem + "." + $0) }
    }
    /// File names (in `directory`) that hold this project's backups and names, current and legacy.
    var auxiliaryFileNames: [String] {
        let backups = TranscriptFormat.allCases.flatMap { f in
            ([Self.backupSuffix] + Self.legacyBackupSuffixes).map { "\(stem).\(f.rawValue).\($0)" }
        }
        return backups + ([Self.sidecarSuffix] + Self.legacySidecarSuffixes).map { "\(stem).\($0)" }
    }

    // MARK: Opening

    /// Opens a transcript or audio file and finds the files that belong with it.
    init(opening url: URL) throws {
        let ext = url.pathExtension.lowercased()
        directory = url.deletingLastPathComponent()

        if Self.audioExtensions.contains(ext) {
            let audioStem = url.deletingPathExtension().lastPathComponent
            audioURL = url
            if Self.transcripts(in: directory, stem: audioStem).isEmpty,
               let other = Self.transcriptStemMatching(audio: audioStem, in: directory) {
                stem = other
            } else {
                stem = audioStem
            }
        } else if TranscriptFormat(rawValue: ext) != nil {
            stem = url.deletingPathExtension().lastPathComponent
        } else {
            throw TranscriptError.unsupported(url.lastPathComponent)
        }

        files = Self.transcripts(in: directory, stem: stem)
        try load()
        if audioURL == nil { audioURL = Self.findAudio(in: directory, stem: stem) }
    }

    private func load() throws {
        // Segments from the best format with timestamps, read from the original (if a backup exists).
        var chosen: (TranscriptFormat, [Segment])?
        for fmt in TranscriptFormat.allCases {
            guard let url = files[fmt], let text = originalText(for: url) else { continue }
            let segs = TranscriptParser.parse(text, format: fmt)
            if segs.isEmpty { files[fmt] = nil; continue }   // e.g. a .txt that is not VoxScriber output
            if chosen == nil { chosen = (fmt, segs) }
        }
        guard let (fmt, segs) = chosen else {
            throw TranscriptError.noSegments(stem)
        }
        timingFormat = fmt
        segments = segs
        var seen = Set<String>()
        labels = segs.compactMap { seen.insert($0.label).inserted ? $0.label : nil }
        if labels.allSatisfy({ $0.hasPrefix("SPEAKER_") }) {
            labels.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        }

        // Assigned names: from the sidecar file, or derived by comparing the original with the current version.
        if let data = ([sidecarURL] + legacySidecarURLs).lazy.compactMap({ try? Data(contentsOf: $0) }).first,
           let side = try? JSONDecoder().decode(Sidecar.self, from: data) {
            names = side.names.filter { labels.contains($0.key) }
            if let a = side.audio {
                let u = URL(fileURLWithPath: a, relativeTo: directory).standardizedFileURL
                if FileManager.default.fileExists(atPath: u.path) && audioURL == nil { audioURL = u }
            }
        } else if let url = files[fmt],
                  FileManager.default.fileExists(atPath: backupURL(for: url).path),
                  let current = try? String(contentsOf: url, encoding: .utf8) {
            let now = TranscriptParser.parse(current, format: fmt)
            if now.count == segs.count {
                for (o, n) in zip(segs, now) where o.label != n.label { names[o.label] = n.label }
            }
        }
    }

    /// For MD (no timestamps) positions are estimated from text length and audio duration.
    func estimateTimings(duration: Double) {
        guard timingsAreEstimated, duration > 0, !segments.isEmpty else { return }
        let weights = segments.map { Double($0.text.count) + 25 }   // +25: small fixed pause per turn
        let total = weights.reduce(0, +)
        var acc = 0.0
        for i in segments.indices {
            segments[i].start = acc / total * duration
            acc += weights[i]
            segments[i].end = acc / total * duration
        }
    }

    // MARK: Statistics

    func segments(for label: String) -> [Segment] { segments.filter { $0.label == label } }

    func speakingTime(for label: String) -> Double {
        segments(for: label).reduce(0) { $0 + max(0, $1.end - $1.start) }
    }

    func displayName(for label: String) -> String {
        let n = (names[label] ?? "").trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? label : n
    }

    // MARK: Saving

    /// Applies the names to all transcript files of this recording. The original is kept once as
    /// `<file>.original`, so names can always be reassigned (or changed) later.
    @discardableResult
    func save() throws -> [URL] {
        let fm = FileManager.default
        var written: [URL] = []
        for fmt in TranscriptFormat.allCases {
            guard let url = files[fmt] else { continue }
            let backup = backupURL(for: url)
            if !fm.fileExists(atPath: backup.path) {
                try fm.copyItem(at: url, to: backup)
            }
            let original = try String(contentsOf: backup, encoding: .utf8)
            let updated = SpeakerRenamer.apply(names, to: original, format: fmt)
            let current = try? String(contentsOf: url, encoding: .utf8)
            if updated != current {
                try updated.write(to: url, atomically: true, encoding: .utf8)
            }
            written.append(url)
        }
        let side = Sidecar(names: names.filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty },
                           audio: audioURL.map { relativePath(of: $0) })
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try enc.encode(side).write(to: sidecarURL, options: .atomic)
        for legacy in legacySidecarURLs where fm.fileExists(atPath: legacy.path) { try? fm.removeItem(at: legacy) }
        return written
    }

    // MARK: Helpers

    private struct Sidecar: Codable {
        var names: [String: String]
        var audio: String?
    }

    /// The backup of `url`: an existing legacy backup if there is one, otherwise `<file>.original`.
    func backupURL(for url: URL) -> URL {
        for suffix in Self.legacyBackupSuffixes {
            let legacy = url.appendingPathExtension(suffix)
            if FileManager.default.fileExists(atPath: legacy.path) { return legacy }
        }
        return url.appendingPathExtension(Self.backupSuffix)
    }

    private func originalText(for url: URL) -> String? {
        let backup = backupURL(for: url)
        let source = FileManager.default.fileExists(atPath: backup.path) ? backup : url
        return try? String(contentsOf: source, encoding: .utf8)
    }

    private func relativePath(of url: URL) -> String {
        if url.deletingLastPathComponent().standardizedFileURL.path == directory.standardizedFileURL.path {
            return url.lastPathComponent
        }
        return url.path
    }

    static func transcripts(in dir: URL, stem: String) -> [TranscriptFormat: URL] {
        var out: [TranscriptFormat: URL] = [:]
        for fmt in TranscriptFormat.allCases {
            let u = dir.appendingPathComponent(stem).appendingPathExtension(fmt.rawValue)
            if FileManager.default.fileExists(atPath: u.path) { out[fmt] = u }
        }
        return out
    }

    private static func contents(of dir: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                                       options: [.skipsHiddenFiles])) ?? []
    }

    /// Finds a transcript whose name contains the audio's name (e.g. "meeting-20261202-1.md" for "20261202-1.m4a").
    static func transcriptStemMatching(audio audioStem: String, in dir: URL) -> String? {
        let candidates = contents(of: dir).filter { TranscriptFormat(rawValue: $0.pathExtension.lowercased()) != nil }
            .map { $0.deletingPathExtension().lastPathComponent }
        if let match = candidates.filter({ $0.localizedCaseInsensitiveContains(audioStem) }).min(by: { $0.count < $1.count }) {
            return match
        }
        // A single transcript in the folder (e.g. "transcript.txt" next to "audio.m4a"): that's the one.
        let unique = Set(candidates)
        return unique.count == 1 ? unique.first : nil
    }

    /// Finds the audio file: first by exactly the same name, then a name contained in it (or the other way round).
    static func findAudio(in dir: URL, stem: String) -> URL? {
        let audio = contents(of: dir).filter { audioExtensions.contains($0.pathExtension.lowercased()) }
        let lower = stem.lowercased()
        if let exact = audio.first(where: { $0.deletingPathExtension().lastPathComponent.lowercased() == lower }) {
            return exact
        }
        let partial = audio.filter {
            let s = $0.deletingPathExtension().lastPathComponent.lowercased()
            return lower.contains(s) || s.contains(lower)
        }
        if let best = partial.max(by: { $0.deletingPathExtension().lastPathComponent.count < $1.deletingPathExtension().lastPathComponent.count }) {
            return best
        }
        // A single audio file in the folder belongs to it, even if the name differs.
        return audio.count == 1 ? audio.first : nil
    }
}
