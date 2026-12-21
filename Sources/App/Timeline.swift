import SwiftUI

/// Hover position of the timeline bar (not @State: in this SDK that is a macro the Command Line Tools lack).
@MainActor
final class TimelineHover: ObservableObject {
    @Published var y: CGFloat?
}

/// Vertical bar with one coloured stripe per turn, scaled to time. Hovering shows the time, speaker and first
/// words; clicking jumps to that turn and plays it.
struct TimelineBar: View {
    @ObservedObject var model: AppModel
    @ObservedObject var player: AudioPlayer
    @StateObject private var hover = TimelineHover()

    static let width: CGFloat = 30
    private let inset: CGFloat = 6

    private var total: Double {
        max(player.duration, model.segments.last?.end ?? 0, 1)
    }

    var body: some View {
        GeometryReader { geo in
            let height = max(geo.size.height - 2 * inset, 1)
            let visible = model.visibleSegments
            let visibleIDs = Set(visible.map(\.id))
            let hovered = hover.y.flatMap { segment(atY: $0, height: height, in: visible) }

            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    for seg in model.segments {
                        let y0 = inset + CGFloat(seg.start / total) * height
                        let h = max(2, CGFloat((seg.end - seg.start) / total) * height - 0.8)
                        let rect = CGRect(x: 5, y: y0, width: size.width - 10, height: h)
                        let active = visibleIDs.contains(seg.id)
                        ctx.fill(Path(rect), with: .color(model.color(for: seg.label).opacity(active ? 0.85 : 0.12)))
                    }
                    for id in [model.selectedSegmentID, hovered?.id].compactMap({ $0 }) {
                        guard let seg = model.segments.first(where: { $0.id == id }) else { continue }
                        let y0 = inset + CGFloat(seg.start / total) * height
                        let h = max(3, CGFloat((seg.end - seg.start) / total) * height)
                        let rect = CGRect(x: 1.5, y: y0 - 1, width: size.width - 3, height: h + 2)
                        ctx.stroke(Path(roundedRect: rect, cornerRadius: 2), with: .color(.primary.opacity(0.8)), lineWidth: 1.5)
                    }
                }
                Playhead(clock: player.clock, total: total, height: height, inset: inset)
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hover.y = p.y
                case .ended: hover.y = nil
                }
            }
            .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                if let seg = segment(atY: v.location.y, height: height, in: visible) { model.jump(to: seg) }
            })
            .overlay(alignment: .topTrailing) {
                if let y = hover.y, let seg = hovered {
                    HoverCard(model: model, segment: seg, coarse: model.project?.timingsAreCoarse ?? false,
                              estimated: model.project?.timingsAreEstimated ?? false)
                        .offset(x: -(Self.width + 6),
                                y: min(max(0, y - 34), max(0, geo.size.height - 110)))
                        .allowsHitTesting(false)
                }
            }
            .help(hover.y == nil ? LocalizedStringKey("Timeline: hover for a preview, click to jump to that moment") : "")
        }
        .frame(width: Self.width)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.5))
        .zIndex(1)
    }

    /// The visible turn at this height, or else the nearest one.
    private func segment(atY y: CGFloat, height: CGFloat, in segs: [Segment]) -> Segment? {
        guard !segs.isEmpty else { return nil }
        let t = Double((y - inset) / height) * total
        if let hit = segs.first(where: { t >= $0.start && t < max($0.end, $0.start + 0.5) }) { return hit }
        return segs.min { distance($0, t) < distance($1, t) }
    }

    private func distance(_ s: Segment, _ t: Double) -> Double {
        t < s.start ? s.start - t : (t > s.end ? t - s.end : 0)
    }
}

/// Line at the current playback position; separate, so only this refreshes 20× a second.
private struct Playhead: View {
    @ObservedObject var clock: PlaybackClock
    let total: Double
    let height: CGFloat
    let inset: CGFloat

    var body: some View {
        Rectangle()
            .fill(Color.primary)
            .frame(height: 2)
            .offset(y: inset + CGFloat(min(clock.currentTime, total) / total) * height - 1)
            .opacity(clock.currentTime > 0 ? 0.9 : 0)
            .allowsHitTesting(false)
    }
}

private struct HoverCard: View {
    @ObservedObject var model: AppModel
    let segment: Segment
    let coarse: Bool
    let estimated: Bool

    var body: some View {
        let words = segment.text.split(separator: " ")
        let preview = words.prefix(14).joined(separator: " ") + (words.count > 14 ? " …" : "")
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text((estimated ? "≈ " : "") + segment.start.clock + (coarse || estimated ? "" : " – " + segment.end.clock))
                    .font(.system(.callout, design: .monospaced).weight(.semibold))
                Circle().fill(model.color(for: segment.label)).frame(width: 9, height: 9)
                Text(model.displayName(segment.label)).font(.callout.weight(.semibold)).lineLimit(1)
            }
            Text(preview)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Text("Click to jump here").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(10)
        .frame(width: 300, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(model.color(for: segment.label).opacity(0.6)))
        .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
    }
}
