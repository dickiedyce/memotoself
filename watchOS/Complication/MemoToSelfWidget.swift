import WidgetKit
import SwiftUI

/// watchOS complication (WidgetKit `accessory` family) showing the number of
/// reminders waiting for your Mac, and the most recent one.
struct MemoToSelfEntry: TimelineEntry {
    let date: Date
    let pendingCount: Int
    let latestText: String?
}

struct MemoToSelfProvider: TimelineProvider {
    func placeholder(in context: Context) -> MemoToSelfEntry {
        MemoToSelfEntry(date: .now, pendingCount: 2, latestText: "Reply to Sam")
    }

    func getSnapshot(in context: Context, completion: @escaping (MemoToSelfEntry) -> Void) {
        completion(MemoToSelfEntry(date: .now, pendingCount: 0, latestText: nil))
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<MemoToSelfEntry>) -> Void) {
        Task {
            let items = (try? await CloudKitStore.shared.fetchItems()) ?? []
            let pending = CaptureItem.pending(items)
            let entry = MemoToSelfEntry(
                date: .now,
                pendingCount: pending.count,
                latestText: pending.first?.text
            )
            // Refresh every 15 min; WidgetKit budget-limits background reloads.
            let next = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now
            completion(Timeline(entries: [entry], policy: .after(next)))
        }
    }
}

struct MemoToSelfWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MemoToSelfEntry

    /// Brain glyph + count number overlaid dead-center on top of it.
    /// Fixed square frame + `.overlay` centering (not ZStack+offset) so the
    /// number can't drift left/right of the glyph regardless of the SF Symbol's
    /// intrinsic aspect ratio. `.widgetAccentable()` on the text is what makes
    /// it pick up the watch face's tint color instead of being forced
    /// monochrome-white on real faces (previews render full color regardless).
    private func brainBadge(iconSize: CGFloat, countSize: CGFloat) -> some View {
        Image(systemName: "brain.head.profile")
            .font(.system(size: iconSize))
            .frame(width: iconSize, height: iconSize)
            .overlay {
                Text("\(entry.pendingCount)")
                    .font(.system(size: countSize, weight: .bold))
                    .foregroundColor(.red)
                    .widgetAccentable()
            }
    }

    var body: some View {
        switch family {
        case .accessoryCorner:
            brainBadge(iconSize: 22, countSize: 11)
                .widgetLabel(entry.pendingCount == 0 ? "Clear" : "Waiting")
        case .accessoryRectangular:
            HStack(spacing: 3) {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 18))
                    .frame(width: 18, height: 18)
                    .overlay(alignment: .topTrailing) {
                        Text("\(entry.pendingCount)")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.red)
                            .widgetAccentable()
                            .offset(x: 4, y: -4)
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text("for Mac").font(.caption2).bold()
                    if let text = entry.latestText {
                        Text(text).lineLimit(2).font(.caption2)
                    }
                }
            }
        case .accessoryCircular:
            brainBadge(iconSize: 24, countSize: 13)
        default:
            brainBadge(iconSize: 22, countSize: 11)
        }
    }
}

struct MemoToSelfWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: MemoToSelfWidgetKind.value, provider: MemoToSelfProvider()) { entry in
            MemoToSelfWidgetView(entry: entry)
                .containerBackground(.clear, for: .widget)
                // Tap the complication -> jump straight into the capture app
                // focused on the text field for immediate dictation.
                .widgetURL(URL(string: "memotoself://capture"))
        }
        .configurationDisplayName("memotoself")
        .description("Reminders waiting for your Mac.")
        .supportedFamilies([.accessoryCorner, .accessoryRectangular, .accessoryCircular])
    }
}

@main
struct MemoToSelfWidgetBundle: WidgetBundle {
    var body: some Widget {
        MemoToSelfWidget()
    }
}