import SwiftUI
import WidgetKit

@main
struct CLOWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Week()) { OutfitView(entry: $0) }
            .configurationDisplayName("Today's outfit")
            .description("What to wear today, from your own closet.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
            // The wood runs to the edge.
            .contentMarginsDisabled()
    }
}

struct Entry: TimelineEntry {
    let date: Date
    /// Nil when CLO hasn't been opened for a week, or the closet is empty.
    let day: MorningDay?
}

/// One entry for each day CLO worked out, changing at midnight, then a nudge to open the app.
struct Week: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, day: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, day: MorningStore.load().timeline(from: .now).first?.day ?? (context.isPreview ? Self.sample : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: MorningStore.load().timeline(from: .now).map { Entry(date: $0.date, day: $0.day) }, policy: .never))
    }

    static let sample = MorningDay(date: .now, reason: "Light top for the heat.", names: "Blue oxford, wide denim, brown loafers", temperature: "31°", symbol: "sun.max")
}

struct OutfitView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    private var full: Bool { mode == .fullColor }
    private var picture: UIImage? {
        MorningStore.image(entry.day?.picture)
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryRectangular: lockScreen
            case .systemMedium: medium
            default: small
            }
        }
        .widgetURL(URL(string: "clo://today"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.day.map { "\($0.reason) \($0.names)" } ?? "Open CLO for your outfit")
    }

    private var small: some View {
        Group {
            if let picture {
                look(picture)
            } else {
                note.padding(16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .containerBackground(for: .widget) { if picture != nil { wood } else { Color.cream } }
    }

    private var medium: some View {
        HStack(spacing: 0) {
            if let picture {
                look(picture)
                    .frame(width: 144)
                    .frame(maxHeight: .infinity)
                    .background { if full { wood } }
            }
            note
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .containerBackground(Color.cream, for: .widget)
    }

    private func look(_ ui: UIImage) -> some View {
        Image(uiImage: ui)
            .resizable()
            .widgetAccentedRenderingMode(.fullColor)
            .scaledToFit()
            .padding(.top, 10)
            .padding(.bottom, 4)
    }

    private var note: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let day = entry.day {
                HStack(spacing: 5) {
                    Text(entry.date, format: .dateTime.weekday(.wide))
                    if let t = day.temperature, let s = day.symbol { Image(systemName: s); Text(t) }
                }
                .font(.dm(13, .semibold)).foregroundStyle(full ? Color.oak : .secondary)
                Text(day.reason).font(.dm(17, .bold)).foregroundStyle(full ? Color.walnut : .primary).lineLimit(3)
                Text(day.names).font(.dm(14)).foregroundStyle(full ? Color.ink : .primary).lineLimit(3)
            } else {
                Text("Open CLO").font(.dm(17, .bold)).foregroundStyle(full ? Color.walnut : .primary)
                Text("Your next outfits show up here.").font(.dm(14)).foregroundStyle(full ? Color.ink : .primary)
            }
        }
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let day = entry.day {
                HStack(spacing: 4) {
                    if let s = day.symbol { Image(systemName: s) }
                    Text(day.reason).lineLimit(1).minimumScaleFactor(0.75)
                }
                .font(.dm(14, .bold)).widgetAccentable()
                Text(day.names).font(.dm(13)).lineLimit(2).privacySensitive()
            } else {
                Text("Open CLO").font(.dm(14, .bold)).widgetAccentable()
                Text("Your next outfits show up here.").font(.dm(13)).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.clear, for: .widget)
    }

    /// The app's lit oak, without the grain.
    private var wood: some View {
        LinearGradient(colors: WoodTone.grain, startPoint: .leading, endPoint: .trailing)
            .overlay(alignment: .top) {
                LinearGradient(colors: [Color.warmLight.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom).frame(height: 70)
            }
            .overlay(alignment: .top) {
                Capsule().fill(WoodTone.lightCore).frame(height: 3).padding(.horizontal, 16).padding(.top, 8)
            }
    }
}
