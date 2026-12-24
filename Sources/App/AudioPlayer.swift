import AVFoundation
import Combine

/// Playback position on its own, so only the player bar refreshes 20× a second, not the whole list.
@MainActor
final class PlaybackClock: ObservableObject {
    @Published var currentTime: Double = 0
}

/// Plays (parts of) the audio file and stops automatically at the end of a fragment.
@MainActor
final class AudioPlayer: ObservableObject {
    @Published private(set) var isPlaying = false
    @Published private(set) var duration: Double = 0
    @Published private(set) var playingSegmentID: Int?
    @Published private(set) var isLoaded = false
    @Published var rate: Float = 1.0 {
        didSet { if isPlaying { player.rate = rate } }
    }

    /// Playing on through the recording, instead of stopping at the end of one fragment.
    @Published private(set) var isContinuous = false
    /// While playing continuously: called with the playback time, returns the turn to highlight.
    var follow: ((Double) -> Int?)?

    let clock = PlaybackClock()
    var currentTime: Double { clock.currentTime }

    private let player = AVPlayer()
    private var stopAt: Double?
    /// While jumping, time updates may still report the old position; those must not stop or move anything.
    private var isSeeking = false
    private var seekCount = 0
    private var observer: Any?
    private var endObserver: Any?

    init() {
        player.automaticallyWaitsToMinimizeStalling = false
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600),
                                                  queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil,
                                                             queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            MainActor.assumeIsolated { self?.reachedEnd(of: item) }
        }
    }

    func load(_ url: URL) async {
        stop()
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        clock.currentTime = 0
        let d = (try? await asset.load(.duration).seconds) ?? 0
        duration = d.isFinite ? d : 0
        isLoaded = true
    }

    func unload() {
        stop()
        player.replaceCurrentItem(with: nil)
        duration = 0
        isLoaded = false
        clock.currentTime = 0
    }

    /// Plays from `start` to `end` (at most `maxLength` seconds), tied to a segment for highlighting.
    /// `preRoll`: start this many seconds early (context, or to catch a start that was marked slightly late).
    func play(from start: Double, to end: Double?, segmentID: Int?, maxLength: Double? = nil, preRoll: Double = 0) {
        guard isLoaded else { return }
        let from = max(0, start - preRoll)
        var until = end
        if let m = maxLength { until = min(until ?? .infinity, start + m) }
        isContinuous = false
        stopAt = until
        playingSegmentID = segmentID
        begin(at: from)
    }

    /// Plays from `time` to the end of the recording; `follow` keeps the highlighted turn up to date.
    func playContinuously(from time: Double) {
        guard isLoaded else { return }
        isContinuous = true
        stopAt = nil
        let from = min(max(0, time), max(duration, 0))
        playingSegmentID = nil      // so `follow` also brings the turn back into view when resuming
        playingSegmentID = follow?(from)
        begin(at: from)
    }

    private func begin(at from: Double) {
        player.pause()
        isPlaying = true
        move(to: from)
    }

    /// Jumps to exactly `time`; playback starts or continues there if `isPlaying` is (still) set.
    private func move(to time: Double) {
        seekCount += 1
        let current = seekCount
        isSeeking = true
        clock.currentTime = time
        player.seek(to: CMTime(seconds: time, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.seekCount == current else { return }     // there is a newer jump
                self.isSeeking = false
                if self.isPlaying { self.player.rate = self.rate }
            }
        }
    }

    func togglePause() {
        guard isLoaded else { return }
        if isPlaying {
            pause()
        } else {
            if let s = stopAt, currentTime >= s - 0.05 { stopAt = nil }
            isPlaying = true
            if !isSeeking { player.rate = rate }
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func stop() {
        seekCount += 1
        isSeeking = false
        player.pause()
        isPlaying = false
        isContinuous = false
        stopAt = nil
        playingSegmentID = nil
    }

    /// Free seeking; the current fragment is released and playback, if any, continues from there.
    func seek(to t: Double) {
        guard isLoaded else { return }
        isContinuous = true
        stopAt = nil
        playingSegmentID = nil
        move(to: min(max(0, t), max(duration, 0)))
    }

    func skip(_ delta: Double) {
        seek(to: currentTime + delta)
    }

    private func tick(_ t: Double) {
        guard t.isFinite, !isSeeking else { return }
        clock.currentTime = t
        if let s = stopAt, t >= s {
            player.pause()
            isPlaying = false
            stopAt = nil
            playingSegmentID = nil
        }
        if isContinuous && isPlaying, let id = follow?(t), id != playingSegmentID { playingSegmentID = id }
    }

    private func reachedEnd(of item: AVPlayerItem?) {
        guard let item, item === player.currentItem, !isSeeking else { return }
        clock.currentTime = duration
        isPlaying = false
        stopAt = nil
        playingSegmentID = nil
    }
}
