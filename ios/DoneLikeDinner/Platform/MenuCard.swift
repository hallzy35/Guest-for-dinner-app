import SwiftUI
import DinnerKit

/// A printed-menu style card for the dinner, to text to guests. Only the occasion, date and dishes: never
/// anyone's allergies, dislikes or your notes about them.
struct MenuCardView: View {
    let title: String
    let date: String
    let time: String?
    let courses: [(course: String, dishes: [String])]
    let host: String

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 6) {
                Text("MENU").font(.system(size: 13, weight: .bold, design: .serif)).kerning(4).foregroundStyle(Palette.campfire)
                Text(title).font(.system(size: 34, weight: .semibold, design: .serif)).multilineTextAlignment(.center)
                Text([date, time].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 15, design: .serif)).italic().opacity(0.85)
            }
            Ornament()
            VStack(spacing: 16) {
                ForEach(Array(courses.enumerated()), id: \.offset) { _, c in
                    VStack(spacing: 4) {
                        if !c.course.isEmpty {
                            Text(c.course.uppercased()).font(.system(size: 11, weight: .bold)).kerning(2.5).foregroundStyle(Palette.campfire)
                        }
                        ForEach(c.dishes, id: \.self) { Text($0).font(.system(size: 20, design: .serif)).multilineTextAlignment(.center) }
                    }
                }
                if courses.isEmpty { Text("To be announced").font(.system(size: 20, design: .serif)).italic() }
            }
            Ornament()
            if !host.isEmpty { Text("With love, \(host)").font(.system(size: 15, design: .serif)).italic().opacity(0.85) }
        }
        .foregroundStyle(Palette.birch)
        .padding(.horizontal, 36)
        .padding(.vertical, 44)
        .frame(width: 420)
        .background(Palette.forest)
        .overlay(RoundedRectangle(cornerRadius: 2).inset(by: 12).strokeBorder(Palette.birch.opacity(0.5), lineWidth: 1))
    }

    private struct Ornament: View {
        var body: some View {
            HStack(spacing: 10) {
                Rectangle().frame(width: 48, height: 1)
                Image(systemName: "diamond.fill").font(.system(size: 7)).foregroundStyle(Palette.campfire)
                Rectangle().frame(width: 48, height: 1)
            }
            .opacity(0.8)
        }
    }
}

struct MenuCardSheet: View {
    @Environment(DinnerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let event: DinnerEvent
    @State private var image: Image?

    private var courses: [(course: String, dishes: [String])] {
        var out: [(course: String, dishes: [String])] = []
        for entry in sortedMenu(store.state, event) {
            guard let r = store.recipe(entry.dishId) else { continue }
            if let last = out.last, last.course == r.course { out[out.count - 1].dishes.append(r.name) } else { out.append((r.course, [r.name])) }
        }
        return out
    }

    private var card: MenuCardView {
        MenuCardView(title: event.displayTitle, date: DateText.long(event.date), time: displayTime(event.time), courses: courses, host: store.profile.authorName)
    }

    private var message: String {
        menuCardText(store.state, event, formattedDate: DateText.long(event.date), hostName: store.profile.authorName)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    card.scaleEffect(0.82).frame(height: nil).shadow(radius: 14, y: 8)
                    Text("Sends the menu card picture and the menu as text. Guests’ allergies and your notes are never included.")
                        .font(.footnote).foregroundStyle(Palette.muted).multilineTextAlignment(.center).padding(.horizontal)
                }
                .padding(.vertical)
            }
            .birchBackground()
            .navigationTitle("Menu card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if let image {
                        ShareLink(item: image, message: Text(message), preview: SharePreview("Menu: \(event.displayTitle)", image: image)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        ShareLink(item: message) { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                }
            }
            .task { render() }
        }
    }

    @MainActor private func render() {
        let renderer = ImageRenderer(content: card.environment(\.colorScheme, .light))
        renderer.scale = 3
        if let ui = renderer.uiImage { image = Image(uiImage: ui) }
    }
}
