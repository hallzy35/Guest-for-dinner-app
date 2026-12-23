import SwiftUI

/// The in-app guide: each topic says why you'd do it, then a few steps using the exact button names.
struct HelpTopic: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let why: String
    let steps: [String]
    var tips: [String] = []
    var trouble: [(String, String)] = []

    static func == (a: HelpTopic, b: HelpTopic) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    static let all: [HelpTopic] = [
        HelpTopic(id: "start", title: "Getting started", symbol: "sparkles",
                  why: "Two minutes to set up, once.",
                  steps: [
                    "Make sure you’re signed in to iCloud (Settings app › your name). That’s what keeps your dinners safe and shares recipes with the family.",
                    "Tell the app your first name in Settings › Your name. It appears on the recipes you add, so the family knows who to ask.",
                    "Coming from the web version? On the web app, Settings › Save backup file. Then here, Settings › Import a backup and pick that file.",
                    "Add the people you cook for under Guests, or just add them to your first dinner.",
                  ],
                  tips: ["Your guests and dinners are private to you. Only recipes are shared with the family."]),
        HelpTopic(id: "plan", title: "Plan a dinner", symbol: "calendar.badge.plus",
                  why: "Pick guests and a menu, and let the app warn you about repeats, allergies and dislikes.",
                  steps: [
                    "Dinners › ＋. Set the date, time and occasion.",
                    "Under Guests, tap Add guest. Each guest shows their drinks, allergies, dislikes, favourites and what you served them last time.",
                    "Tap Find dishes for these guests to browse recipes none of them has had that don’t clash with an allergy or dislike. Their favourites come first.",
                    "Or tap Add a dish under Menu to pick one directly.",
                    "Read the coloured notes above the menu: Allergy and Dislike need a change; Served before is just so you know; a heart means they love it.",
                  ],
                  tips: ["The allergy check matches words in dish names, main ingredients and ingredient lines. Always double-check anything serious.",
                         "There’s no Save button: everything saves as you go."]),
        HelpTopic(id: "find", title: "Find dishes for your guests", symbol: "sparkle.magnifyingglass",
                  why: "A shortlist of recipes that suit everyone at the table.",
                  steps: [
                    "From a dinner with guests, tap Find dishes for these guests.",
                    "Favourites of these guests come first, with when they last had each one.",
                    "The two switches hide dishes any of them has had before, and dishes that clash with an allergy or dislike.",
                    "Search, sort and filter just like the Recipes tab. Tap ＋ to add a dish, then go back to the dinner.",
                  ]),
        HelpTopic(id: "favourites", title: "Favourite dishes", symbol: "heart",
                  why: "Remember what a guest loved so you can serve it again, without it being flagged as a repeat.",
                  steps: [
                    "On a dinner’s menu, tap the heart next to a dish to make it a favourite of everyone at that dinner. Tap again to undo.",
                    "Or open the guest and add dishes under Favourite dishes.",
                  ],
                  tips: ["An allergy or dislike always wins: a favourite that clashes is still hidden when planning."]),
        HelpTopic(id: "shop", title: "Shopping list", symbol: "cart",
                  why: "Every ingredient for the menu, so you can tick off what you have and shop for the rest.",
                  steps: [
                    "Put the dishes on the menu first, then tap Shopping list on the dinner.",
                    "Tick anything you already have. Ticks are saved with the dinner.",
                    "Share sends what’s left to Notes, Messages or Reminders. Print prints it.",
                  ],
                  tips: ["Ingredients are listed by dish exactly as written on the recipe, so amounts aren’t added together."]),
        HelpTopic(id: "after", title: "After the dinner", symbol: "text.bubble",
                  why: "Notes you’ll be glad of next time these guests come.",
                  steps: [
                    "Open the dinner. Next to each dish choose how it went: Loved it, Fine or Fell flat.",
                    "Under Notes, fill in drinks served, what worked and what didn’t.",
                    "Learned something about a guest? Add it on their page: a new dislike, an allergy, a drink they liked.",
                  ]),
        HelpTopic(id: "share", title: "Send the menu to guests", symbol: "envelope.open",
                  why: "A pretty menu card for the family group chat.",
                  steps: [
                    "Open the dinner and tap Share menu card.",
                    "Pick Messages, WhatsApp or Mail. The card is sent as a picture with the menu as text.",
                  ],
                  tips: ["Guests’ allergies, dislikes and your notes are never included."]),
        HelpTopic(id: "recipes", title: "Browse and edit recipes", symbol: "book",
                  why: "The Recipes tab works like the index at the back of a cookbook.",
                  steps: [
                    "Pick how to browse: By category, By style, Best rated, Under 30 minutes or A–Z. Search by name, ingredient or source.",
                    "Filters narrows by who added the recipe, category, course, style, complexity, stars or total time.",
                    "Switch between Cards and Index. In the Index, tap a column heading to sort by it; tap again to reverse.",
                    "Open a recipe to see the full card. Edit to change it, Done when finished.",
                  ],
                  tips: ["Recipes are shared with the whole family. You can edit the ones you added; for anyone else’s, use More › Make my own copy."]),
        HelpTopic(id: "add-recipes", title: "Add recipes", symbol: "plus.rectangle.on.rectangle",
                  why: "Four ways in, from one dish to a whole cookbook.",
                  steps: [
                    "One dish: Recipes › ＋ › One recipe, then fill in the card.",
                    "Scan a page: Recipes › ＋ › Scan a page. Photograph a cookbook page or a handwritten card; the app reads it on your phone and you check it before saving.",
                    "A list of titles: Recipes › ＋ › Many at once. Paste or scan a contents page, check the list, then add them.",
                    "A recipe or backup file: Recipes › ＋ › Recipe file, or Settings › Import a backup. Both take the same files. You see the list first, and anything that won’t be loaded says why.",
                  ]),
        HelpTopic(id: "guests", title: "Guests", symbol: "person.2",
                  why: "Everything you know about each guest, in one place.",
                  steps: [
                    "Open a guest from Guests, or tap their name on a dinner.",
                    "Fill in Drinks, Allergies, Dislikes (separate with commas), Loves and Notes.",
                    "Below are their favourite dishes and every visit, with what you served.",
                    "Same person entered twice? Use Combine with… to merge them. Their visits and preferences are kept.",
                  ]),
        HelpTopic(id: "calendar", title: "Calendar", symbol: "calendar",
                  why: "Put the dinner in your calendar with the guest list, menu and allergies in the notes.",
                  steps: [
                    "On a dinner, tap Add to Calendar, check the details and tap Add.",
                    "To add every upcoming dinner at once: Dinners › the calendar button.",
                  ]),
        HelpTopic(id: "siri", title: "Siri and the widget", symbol: "mic",
                  why: "Check the next dinner without opening the app.",
                  steps: [
                    "Ask Siri “Who’s coming to dinner in Done Like Dinner?” or “What’s on the menu in Done Like Dinner?”.",
                    "Touch and hold the Home Screen, tap Edit › Add Widget, and choose Done Like Dinner to see the next dinner and any allergy warnings.",
                  ]),
        HelpTopic(id: "devices", title: "iCloud, backups and other devices", symbol: "icloud",
                  why: "Your iPhone and iPad stay in step through iCloud.",
                  steps: [
                    "Sign in to the same Apple Account on each device. Your dinners and guests appear on all of them.",
                    "Recipes are shared with everyone in the family who uses the app.",
                    "Settings › Save a backup makes a file you can keep in iCloud Drive or use with the web version.",
                  ],
                  tips: ["Not signed in to iCloud? Everything still works, but stays on this device only until you sign in."],
                  trouble: [
                    ("A recipe from the family hasn’t appeared", "Pull down on the Recipes list to refresh. New recipes can take a minute."),
                    ("My dinners aren’t on my iPad", "Check both devices are signed in to the same Apple Account with iCloud Drive on."),
                    ("I can’t edit a recipe", "Only the person who added it can. Use More › Make my own copy to keep your version."),
                  ]),
    ]
}

struct HelpView: View {
    var initialTopic: String?
    @State private var expanded: Set<String> = []

    var body: some View {
        List {
            Section {
                Text("Everything you need to know, a step at a time.")
                    .font(.subheadline).foregroundStyle(Palette.muted)
                    .listRowBackground(Color.clear)
            }
            ForEach(HelpTopic.all) { topic in
                DisclosureGroup(isExpanded: Binding(
                    get: { expanded.contains(topic.id) },
                    set: { if $0 { expanded.insert(topic.id) } else { expanded.remove(topic.id) } }
                )) {
                    TopicBody(topic: topic)
                } label: {
                    Label { Text(topic.title).font(.display(.headline)) } icon: { Image(systemName: topic.symbol).foregroundStyle(Palette.pine) }
                }
                .id(topic.id)
            }
        }
        .scrollContentBackground(.hidden)
        .birchBackground()
        .navigationTitle("Help")
        .onAppear { if let initialTopic { expanded.insert(initialTopic) } }
    }

    private struct TopicBody: View {
        let topic: HelpTopic
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text(topic.why).font(.callout.italic()).foregroundStyle(Palette.muted)
                ForEach(Array(topic.steps.enumerated()), id: \.offset) { i, step in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(i + 1)").font(.caption.weight(.bold)).foregroundStyle(Palette.onPine)
                            .frame(width: 20, height: 20).background(Circle().fill(Palette.pine))
                        Text(step).fixedSize(horizontal: false, vertical: true)
                    }
                }
                ForEach(topic.tips, id: \.self) { tip in
                    Label(tip, systemImage: "lightbulb").font(.footnote).foregroundStyle(Palette.ochreInk)
                }
                ForEach(topic.trouble.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(topic.trouble[i].0).font(.subheadline.weight(.semibold))
                        Text(topic.trouble[i].1).font(.subheadline).foregroundStyle(Palette.muted)
                    }
                }
            }
            .padding(.vertical, 6)
        }
    }
}
