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

    var body: some View {
        switch family {
        case .accessoryCorner:
            Text("\(entry.pendingCount)")
                .widgetLabel(entry.pendingCount == 0 ? "Clear" : "Waiting")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("\(entry.pendingCount) for Mac", systemImage: "note.text")
                    .font(.headline)
                if let text = entry.latestText {
                    Text(text).lineLimit(2).font(.caption2)
                }
            }
        case .accessoryCircular:
            Gauge(value: 0) {
                Text("\(entry.pendingCount)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
        default:
            Text("\(entry.pendingCount)")
        }
    }
}

struct MemoToSelfWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MemoToSelf", provider: MemoToSelfProvider()) { entry in
            MemoToSelfWidgetView(entry: entry)
                .containerBackground(.clear, for: .widget)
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