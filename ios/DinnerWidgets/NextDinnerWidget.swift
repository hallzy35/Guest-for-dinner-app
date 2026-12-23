import WidgetKit
import SwiftUI

@main
struct DinnerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NextDinnerWidget()
    }
}

struct DinnerEntry: TimelineEntry {
    let date: Date
    let dinner: WidgetSnapshot.Dinner?
    let later: Int
}

struct DinnerProvider: TimelineProvider {
    func placeholder(in context: Context) -> DinnerEntry { DinnerEntry(date: .now, dinner: .preview, later: 1) }

    func getSnapshot(in context: Context, completion: @escaping (DinnerEntry) -> Void) {
        let entry = entries(from: .now).first ?? DinnerEntry(date: .now, dinner: nil, later: 0)
        completion(context.isPreview && entry.dinner == nil ? placeholder(in: context) : entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<DinnerEntry>) -> Void) {
        let list = entries(from: .now)
        // Move on at midnight so a finished dinner drops off; the app also reloads the widget on every change.
        let midnight = Calendar.current.startOfDay(for: .now.addingTimeInterval(86_400))
        completion(Timeline(entries: list, policy: .after(midnight)))
    }

    private func entries(from now: Date) -> [DinnerEntry] {
        let today = Self.isoDay(now)
        let upcoming = WidgetSnapshot.load().upcoming(today: today)
        return [DinnerEntry(date: now, dinner: upcoming.first, later: max(0, upcoming.count - 1))]
    }

    static func isoDay(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

struct NextDinnerWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextDinner", provider: DinnerProvider()) { entry in
            NextDinnerView(entry: entry)
                .containerBackground(for: .widget) { Palette.forest }
                .widgetURL(entry.dinner.map { DeepLink.event($0.id).url } ?? DeepLink.newEvent.url)
        }
        .configurationDisplayName("Next dinner")
        .description("Who’s coming, what’s on the menu, and any allergy to watch.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

struct NextDinnerView: View {
    @Environment(\.widgetFamily) private var family
    let entry: DinnerEntry

    var body: some View {
        if let d = entry.dinner {
            switch family {
            case .accessoryInline:
                Text("\(Self.when(d)) · \(d.guests.count) coming")
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.title.isEmpty ? "Dinner" : d.title).font(.headline).widgetAccentable()
                    Text(Self.when(d)).font(.caption)
                    if !d.clashes.isEmpty {
                        Label("\(d.clashes.count) allergy clash", systemImage: "exclamationmark.triangle.fill").font(.caption)
                    } else {
                        Text(d.guests.joined(separator: ", ")).font(.caption).lineLimit(1)
                    }
                }
            case .systemSmall: small(d)
            default: large(d, roomy: family == .systemLarge)
            }
        } else {
            empty
        }
    }

    private func small(_ d: WidgetSnapshot.Dinner) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.when(d).uppercased()).font(.system(size: 11, weight: .bold)).kerning(1).foregroundStyle(Palette.campfire)
            Text(d.title.isEmpty ? "Dinner" : d.title).font(.system(size: 18, weight: .semibold, design: .serif)).lineLimit(2)
            Spacer(minLength: 0)
            if !d.guests.isEmpty {
                Label("\(d.guests.count)", systemImage: "person.2.fill").font(.caption.weight(.medium))
            }
            if !d.clashes.isEmpty {
                ClashBadge(text: d.clashes.count == 1 ? "Allergy clash" : "\(d.clashes.count) clashes")
            } else if !d.allergies.isEmpty {
                Label("\(d.allergies.count) with allergies", systemImage: "exclamationmark.triangle").font(.caption2).opacity(0.8)
            }
        }
        .foregroundStyle(Palette.birch)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func large(_ d: WidgetSnapshot.Dinner, roomy: Bool) -> some View {
        VStack(alignment: .leading, spacing: roomy ? 10 : 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.when(d).uppercased()).font(.system(size: 11, weight: .bold)).kerning(1).foregroundStyle(Palette.campfire)
                    Text(d.title.isEmpty ? "Dinner" : d.title).font(.system(size: 20, weight: .semibold, design: .serif)).lineLimit(1)
                }
                Spacer()
                if entry.later > 0 { Text("+\(entry.later) more").font(.caption2).opacity(0.7) }
            }
            if !d.guests.isEmpty {
                Label(d.guests.joined(separator: ", "), systemImage: "person.2.fill").font(.caption).lineLimit(roomy ? 2 : 1)
            }
            if !d.clashes.isEmpty {
                ForEach(d.clashes.prefix(roomy ? 4 : 1), id: \.self) { ClashBadge(text: $0) }
            } else if !d.allergies.isEmpty {
                Label(d.allergies.joined(separator: " · "), systemImage: "exclamationmark.triangle").font(.caption2).lineLimit(roomy ? 3 : 1).opacity(0.85)
            }
            if !d.menu.isEmpty {
                Divider().overlay(Palette.birch.opacity(0.3))
                Text(d.menu.prefix(roomy ? 8 : 2).joined(separator: roomy ? "\n" : " · "))
                    .font(.system(size: roomy ? 15 : 13, design: .serif)).lineLimit(roomy ? 8 : 1)
            } else if roomy {
                Text("No menu yet").font(.system(size: 15, design: .serif)).italic().opacity(0.7)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Palette.birch)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var empty: some View {
        VStack(alignment: family == .systemSmall ? .leading : .center, spacing: 6) {
            Image(systemName: "fork.knife").font(.title2).foregroundStyle(Palette.campfire)
            Text("No dinners planned").font(.system(size: 16, weight: .semibold, design: .serif))
            Text("Tap to plan one").font(.caption).opacity(0.7)
        }
        .foregroundStyle(Palette.birch)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    static func when(_ d: WidgetSnapshot.Dinner) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        guard let date = f.date(from: d.date) else { return d.date }
        let cal = Calendar.current
        var day: String
        if cal.isDateInToday(date) { day = "Tonight" }
        else if cal.isDateInTomorrow(date) { day = "Tomorrow" }
        else { day = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) }
        let parts = d.time.split(separator: ":").compactMap { Int($0) }
        if parts.count == 2, let t = cal.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: date) {
            day += " · " + t.formatted(date: .omitted, time: .shortened)
        }
        return day
    }
}

private struct ClashBadge: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(Color(red: 0.97, green: 0.84, blue: 0.80)))
            .foregroundStyle(Color(red: 0.55, green: 0.12, blue: 0.08))
    }
}

extension WidgetSnapshot.Dinner {
    static let preview = WidgetSnapshot.Dinner(
        id: "preview", date: DinnerProvider.isoDay(.now.addingTimeInterval(2 * 86_400)), time: "19:00",
        title: "Margaret’s birthday", guests: ["Margaret", "David", "Anne"],
        menu: ["Prawn cocktail", "Roast lamb with rosemary", "Lemon posset"],
        allergies: ["David: shellfish"], clashes: ["Prawn cocktail (David)"])
}

#Preview(as: .systemMedium) { NextDinnerWidget() } timeline: {
    DinnerEntry(date: .now, dinner: .preview, later: 2)
    DinnerEntry(date: .now, dinner: nil, later: 0)
}
