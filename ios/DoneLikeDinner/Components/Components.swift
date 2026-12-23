import SwiftUI
import DinnerKit

// MARK: - cards and surfaces

struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.line.opacity(0.6), lineWidth: 0.5))
            .shadow(color: Palette.pine.opacity(0.06), radius: 10, y: 4)
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardModifier(padding: padding)) }

    /// The birch page background behind lists and forms.
    func birchBackground() -> some View {
        scrollContentBackground(.hidden).background(Palette.background.ignoresSafeArea())
    }
}

/// A section heading in the display serif.
struct SectionTitle: View {
    let text: String
    var trailing: String?
    init(_ text: String, trailing: String? = nil) {
        self.text = text
        self.trailing = trailing
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(.display(.title3)).foregroundStyle(Palette.ink)
            if let trailing { Text(trailing).font(.subheadline).foregroundStyle(Palette.muted) }
            Spacer()
        }
        .accessibilityAddTraits(.isHeader)
        .padding(.top, 8)
    }
}

// MARK: - tags

struct TagView: View {
    let flag: Flag
    let text: String
    var body: some View {
        Label {
            Text(text).lineLimit(2)
        } icon: {
            Image(systemName: flag.symbol).imageScale(.small)
        }
        .font(.footnote.weight(.medium))
        .foregroundStyle(flag.ink)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(flag.background, in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

struct ReceptionTag: View {
    let reception: Reception
    var body: some View {
        if reception != .none {
            Text(reception.label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(reception == .hit ? Palette.likeInk : reception == .miss ? Palette.dislikeInk : Palette.muted)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(reception == .hit ? Palette.likeBG : reception == .miss ? Palette.dislikeBG : Palette.field, in: Capsule())
        }
    }
}

/// A guest's preferences as tags: drinks, allergies, dislikes, loves.
struct PreferenceTags: View {
    let guest: Guest
    var body: some View {
        FlowLayout(spacing: 6) {
            if !guest.drinks.isEmpty { TagView(flag: .drink, text: guest.drinks) }
            ForEach(guest.allergies, id: \.self) { TagView(flag: .allergy, text: "Allergy: \($0)") }
            ForEach(guest.dislikes, id: \.self) { TagView(flag: .dislike, text: $0) }
            if !guest.likes.isEmpty { TagView(flag: .like, text: guest.likes) }
        }
    }

    static func isEmpty(_ g: Guest) -> Bool { g.drinks.isEmpty && g.allergies.isEmpty && g.dislikes.isEmpty && g.likes.isEmpty }
}

// MARK: - stars

struct StarsView: View {
    let stars: Double
    var size: Font = .caption
    var body: some View {
        if stars > 0 {
            HStack(spacing: 1) {
                ForEach(0..<5) { i in
                    let v = stars - Double(i)
                    Image(systemName: v >= 1 ? "star.fill" : v >= 0.5 ? "star.leadinghalf.filled" : "star")
                }
            }
            .font(size)
            .foregroundStyle(Palette.ochre)
            .accessibilityElement()
            .accessibilityLabel("\(stars.formatted()) stars")
        }
    }
}

// MARK: - flow layout

/// Lays out tags left to right, wrapping onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(bounds.width, subviews) {
            var x = bounds.minX
            for i in row.indices {
                let size = subviews[i].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += min(size.width, bounds.width) + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ maxWidth: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            let w = min(size.width, maxWidth)
            if !rows[rows.count - 1].indices.isEmpty && rows[rows.count - 1].width + spacing + w > maxWidth { rows.append(Row()) }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + w
            row.height = max(row.height, size.height)
            row.indices.append(i)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}

// MARK: - empty states

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Palette.ochre)
            Text(title).font(.display(.title2)).multilineTextAlignment(.center)
            Text(message).font(.body).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.borderedProminent).padding(.top, 4)
            }
        }
        .padding(32)
        .frame(maxWidth: 460)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - toast

struct ToastOverlay: ViewModifier {
    @Binding var message: String?
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let message {
                Text(message)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Palette.onPine)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(Palette.pine, in: Capsule())
                    .shadow(radius: 8, y: 4)
                    .padding(.bottom, 70)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .task(id: message) {
                        UIAccessibility.post(notification: .announcement, argument: message)
                        try? await Task.sleep(for: .seconds(2.4))
                        withAnimation { self.message = nil }
                    }
            }
        }
        .animation(.spring(duration: 0.3), value: message)
    }
}

// MARK: - dates

enum DateText {
    static func date(_ iso: String) -> Date? {
        let p = iso.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// "Sat 26 Dec 2026"
    static func short(_ iso: String) -> String {
        guard let d = date(iso) else { return "No date" }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
    }

    /// "Saturday, 26 December"
    static func long(_ iso: String) -> String {
        guard let d = date(iso) else { return "No date" }
        return d.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// "Saturday", "Tomorrow", "Today", or a date further out.
    static func relative(_ iso: String, today: String) -> String {
        if iso == today { return "Today" }
        if iso == addDays(today, 1) { return "Tomorrow" }
        if iso > today, iso < addDays(today, 7), let d = date(iso) { return d.formatted(.dateTime.weekday(.wide)) }
        return short(iso)
    }

    static func iso(_ date: Date) -> String { isoDay(date) }
}

extension DinnerEvent {
    var displayTitle: String { title.isEmpty ? "Dinner" : title }
}
