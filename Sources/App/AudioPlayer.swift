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

    let clock = PlaybackClock()
    var currentTime: Double { clock.currentTime }

    private let player = AVPlayer()
    private var stopAt: Double?
    private var observer: Any?

    init() {
        player.automaticallyWaitsToMinimizeStalling = false
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600),
                                                  queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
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
        stopAt = until
        playingSegmentID = segmentID
        clock.currentTime = from
        player.pause()
        player.seek(to: CMTime(seconds: from, preferredTimescale: 600),
                    toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] done in
            guard done else { return }
            Task { @MainActor in
                guard let self, self.playingSegmentID == segmentID else { return }
                self.player.rate = self.rate
                self.isPlaying = true
            }
        }
    }

    func togglePause() {
        guard isLoaded else { return }
        if isPlaying {
            pause()
        } else {
            if let s = stopAt, currentTime >= s - 0.05 { stopAt = nil }
            player.rate = rate
            isPlaying = true
        }
    }

    func pause() {
        player.pause()
        isPlaying = false
    }

    func stop() {
        player.pause()
        isPlaying = false
        stopAt = nil
        playingSegmentID = nil
    }

    /// Free seeking; the current fragment is released.
    func seek(to t: Double) {
        guard isLoaded else { return }
        stopAt = nil
        playingSegmentID = nil
        let clamped = min(max(0, t), max(duration, 0))
        clock.currentTime = clamped
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func skip(_ delta: Double) {
        let wasPlaying = isPlaying
        seek(to: currentTime + delta)
        if wasPlaying { player.rate = rate }
    }

    private func tick(_ t: Double) {
        guard t.isFinite else { return }
        clock.currentTime = t
        if let s = stopAt, t >= s {
            player.pause()
            isPlaying = false
            stopAt = nil
            playingSegmentID = nil
        }
        if isPlaying && player.rate == 0 && duration > 0 && t >= duration - 0.1 {
            isPlaying = false
            playingSegmentID = nil
        }
    }
}
