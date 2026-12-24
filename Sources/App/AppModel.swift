import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published private(set) var project: TranscriptProject?
    @Published private(set) var segments: [Segment] = []
    @Published private(set) var labels: [String] = []
    @Published var names: [String: String] = [:] {
        didSet { if names != oldValue { isDirty = true } }
    }
    @Published private(set) var isDirty = false
    @Published var filterLabel: String?
    @Published var selectedSegmentID: Int?
    @Published var searchText = ""
    @Published var errorMessage: String?
    @Published var statusMessage: String?
    @Published var showRetranscribe = false
    /// Asks the speakers panel to focus the name field of this label.
    @Published var focusRequest: String?
    @Published var dropTargeted = false
    /// Asks the list to scroll to this segment.
    @Published var scrollRequest: ScrollRequest?
    /// Show the full text of every turn instead of the first three lines.
    @Published var expandAll = UserDefaults.standard.bool(forKey: "expandAll") {
        didSet {
            UserDefaults.standard.set(expandAll, forKey: "expandAll")
            // All rows change height; keep the turn you were at in view.
            if let id = player.playingSegmentID ?? selectedSegmentID { scrollRequest = ScrollRequest(id: id) }
        }
    }
    @Published private(set) var knownNames: [String] = UserDefaults.standard.stringArray(forKey: "knownNames") ?? []

    let player = AudioPlayer()
    private var sampleIndex: [String: Int] = [:]

    /// The selection that playback already reached. If the user has selected another turn since, the play button
    /// starts there; otherwise it continues from the current position.
    private var playedSelection: Int?

    private init() {
        player.follow = { [weak self] time in self?.follow(time) }
    }

    // MARK: Opening

    func showOpenPanel() {
        guard confirmDiscardChanges() else { return }
        let panel = NSOpenPanel()
        panel.title = String(localized: "Open a VoxScriber transcript or recording")
        panel.message = String(localized: "Choose the .md, .json, .txt, .srt or .vtt file from VoxScriber, or the audio recording itself.")
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        let exts = TranscriptFormat.allCases.map(\.rawValue) + TranscriptProject.audioExtensions
        panel.allowedContentTypes = exts.compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url { open(url, askToDiscard: false) }
    }

    func open(_ url: URL, askToDiscard: Bool = true) {
        if askToDiscard && !confirmDiscardChanges() { return }
        do {
            let p = try TranscriptProject(opening: url)
            player.unload()
            project = p
            labels = p.labels
            segments = p.segments
            names = p.names
            isDirty = false
            filterLabel = nil
            selectedSegmentID = nil
            playedSelection = nil
            searchText = ""
            sampleIndex = [:]
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            Task { await loadAudio() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func reload() {
        guard let p = project, let url = p.files.values.first else { return }
        isDirty = false
        open(url, askToDiscard: false)
    }

    func chooseAudio() {
        guard let p = project else { return }
        let panel = NSOpenPanel()
        panel.title = String(localized: "Choose the audio recording for this transcript")
        panel.directoryURL = p.directory
        panel.allowedContentTypes = TranscriptProject.audioExtensions.compactMap { UTType(filenameExtension: $0) }
        if panel.runModal() == .OK, let url = panel.url {
            p.audioURL = url
            isDirty = true
            Task { await loadAudio() }
        }
    }

    private func loadAudio() async {
        guard let p = project, let url = p.audioURL else { return }
        await player.load(url)
        if p.timingsAreEstimated {
            p.estimateTimings(duration: player.duration)
            segments = p.segments
        }
    }

    // MARK: Saving

    @discardableResult
    func save() -> Bool {
        guard let p = project else { return false }
        p.names = names
        do {
            let files = try p.save()
            isDirty = false
            rememberNames()
            let list = files.map(\.lastPathComponent).joined(separator: ", ")
            flash(String(localized: "Saved to \(list)"))
            return true
        } catch {
            errorMessage = String(localized: "Saving failed: \(error.localizedDescription)")
            return false
        }
    }

    /// Asks what to do with unsaved changes. Returns `true` if it is fine to continue.
    func confirmDiscardChanges() -> Bool {
        guard isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = String(localized: "Do you want to save the speaker names?")
        alert.informativeText = String(localized: "You assigned names that are not in the transcript files yet.")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.addButton(withTitle: String(localized: "Don’t Save"))
        switch alert.runModal() {
        case .alertFirstButtonReturn: return save()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    private func rememberNames() {
        var set = knownNames
        for n in names.values.map({ $0.trimmingCharacters(in: .whitespaces) }) where !n.isEmpty && !set.contains(n) {
            set.append(n)
        }
        set.sort { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        knownNames = set
        UserDefaults.standard.set(set, forKey: "knownNames")
    }

    func forgetKnownName(_ n: String) {
        knownNames.removeAll { $0 == n }
        UserDefaults.standard.set(knownNames, forKey: "knownNames")
    }

    func flash(_ message: String) {
        statusMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            if statusMessage == message { statusMessage = nil }
        }
    }

    // MARK: Speakers

    func displayName(_ label: String) -> String {
        let n = (names[label] ?? "").trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? label : n
    }

    func isNamed(_ label: String) -> Bool {
        !(names[label] ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    func binding(for label: String) -> Binding<String> {
        Binding(get: { self.names[label] ?? "" }, set: { self.names[label] = $0 })
    }

    func color(for label: String) -> Color {
        let palette: [Color] = [.blue, .orange, .green, .pink, .purple, .teal, .red, .brown, .indigo, .mint, .yellow, .cyan]
        let i = labels.firstIndex(of: label) ?? 0
        return palette[i % palette.count]
    }

    func segmentCount(_ label: String) -> Int { segments.lazy.filter { $0.label == label }.count }

    func speakingTime(_ label: String) -> Double {
        segments.reduce(0) { $1.label == label ? $0 + max(0, $1.end - $1.start) : $0 }
    }

    /// Other labels that were given the same name (merged speakers).
    func sharesName(_ label: String) -> [String] {
        guard isNamed(label) else { return [] }
        let n = displayName(label).lowercased()
        return labels.filter { $0 != label && isNamed($0) && displayName($0).lowercased() == n }
    }

    var visibleSegments: [Segment] {
        let q = searchText.trimmingCharacters(in: .whitespaces)
        return segments.filter { s in
            (filterLabel == nil || s.label == filterLabel) &&
            (q.isEmpty || s.text.localizedCaseInsensitiveContains(q))
        }
    }

    // MARK: Playback

    func play(_ seg: Segment) {
        selectedSegmentID = seg.id
        if player.playingSegmentID == seg.id && player.isPlaying {
            player.pause()
        } else if player.playingSegmentID == seg.id && !player.isPlaying {
            player.togglePause()
        } else {
            playRange(seg)
        }
    }

    /// From the timeline bar: select, scroll the list to it and play.
    func jump(to seg: Segment) {
        if filterLabel != nil && filterLabel != seg.label { filterLabel = nil }
        selectedSegmentID = seg.id
        scrollRequest = ScrollRequest(id: seg.id)
        if player.isContinuous && player.isPlaying {
            player.playContinuously(from: seg.start)     // already listening on: keep doing that from here
        } else {
            playRange(seg)
        }
    }

    private func playRange(_ seg: Segment, maxLength: Double? = nil) {
        playedSelection = seg.id
        let p = project
        let preRoll: Double
        let end: Double
        if p?.timingsAreEstimated ?? false {
            preRoll = 3; end = seg.end + 5            // estimated: generous margin on both sides
        } else if p?.timingsAreCoarse ?? false {
            preRoll = 0; end = seg.end + 0.3          // TXT: start is already rounded down
        } else {
            preRoll = 0.1; end = seg.end + 0.2        // JSON/SRT/VTT: exact times
        }
        player.play(from: seg.start, to: end, segmentID: seg.id, maxLength: maxLength, preRoll: preRoll)
    }

    /// Plays a characteristic fragment of this speaker; each further click plays another one.
    func playSample(for label: String) {
        // Turns of at least 3 s and 4 words first (you almost certainly hear only this speaker in those),
        // longest first; short turns such as "Yes." only after that.
        let own = segments.filter { $0.label == label }
        func solid(_ s: Segment) -> Bool { s.end - s.start >= 3 && s.text.split(separator: " ").count >= 4 }
        let byLength: (Segment, Segment) -> Bool = { ($0.end - $0.start) > ($1.end - $1.start) }
        let candidates = own.filter(solid).sorted(by: byLength) + own.filter { !solid($0) }.sorted(by: byLength)
        guard !candidates.isEmpty else { return }
        let i = (sampleIndex[label] ?? 0) % candidates.count
        sampleIndex[label] = i + 1
        let seg = candidates[i]
        selectedSegmentID = seg.id
        scrollRequest = ScrollRequest(id: seg.id)
        playRange(seg, maxLength: 12)
    }

    /// The play button in the player bar and the space bar: plays on through the recording while the list follows.
    func togglePlayback() {
        if player.isPlaying {
            player.pause()
        } else if selectedSegmentID != playedSelection,
                  let seg = segments.first(where: { $0.id == selectedSegmentID }) {
            player.playContinuously(from: seg.start)
        } else if player.currentTime >= player.duration - 0.2 {
            player.playContinuously(from: 0)
        } else {
            player.playContinuously(from: player.currentTime)
        }
    }

    /// Moves the playback position (slider, ±5 s); the play button continues from there.
    func seek(to time: Double) {
        playedSelection = selectedSegmentID
        player.seek(to: time)
    }

    func skip(_ delta: Double) {
        playedSelection = selectedSegmentID
        player.skip(delta)
    }

    /// While playing continuously: selects the turn being spoken and brings it into view when it changes.
    private func follow(_ time: Double) -> Int? {
        guard let seg = segments.turn(at: time) else { return nil }
        if seg.id != player.playingSegmentID {
            selectedSegmentID = seg.id
            playedSelection = seg.id
            scrollRequest = ScrollRequest(id: seg.id, following: true)
        }
        return seg.id
    }

    var currentSegment: Segment? {
        if let id = player.playingSegmentID { return segments.first { $0.id == id } }
        return segments.turn(at: player.currentTime)
    }
}

struct ScrollRequest: Equatable {
    let id: Int
    /// Following the audio: move along smoothly and keep the text that comes next in view.
    var following = false
}

extension Double {
    var clock: String {
        guard isFinite else { return "--:--" }
        let s = Int(self.rounded(.down))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%02d:%02d", s / 60, s % 60)
    }
}
