import SwiftUI
import DinnerKit

/// Search everything, see what's coming up and what you served recently.
struct HomeView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(Router.self) private var router
    @State private var query = ""

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    homeContent
                } else {
                    SearchResultsView(query: query)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 32)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .birchBackground()
        .navigationTitle("Done Like Dinner")
        .searchable(text: $query, prompt: "Guests, dishes, drinks, notes…")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { newDinner() } label: { Label("Plan a dinner", systemImage: "plus") }
                    .accessibilityIdentifier("home.plan")
            }
        }
        .onAppear { store.pruneEmptyEvents(except: router.openEventIDs) }
        .refreshable { await store.recipeSync?.refresh() }
    }

    @ViewBuilder private var homeContent: some View {
        let today = store.today
        let upcoming = upcomingEvents(store.state, today: today)
        let recent = Array(sortEventsDesc(store.state.events.filter { $0.date < today }).prefix(6))

        if store.sync.account == .noAccount {
            Label(store.sync.summary, systemImage: "icloud.slash")
                .font(.subheadline)
                .foregroundStyle(Palette.muted)
                .card()
        }

        if store.state.events.isEmpty && store.state.guests.isEmpty {
            EmptyStateView(
                symbol: "fork.knife.circle",
                title: "Your table, remembered",
                message: "Record a dinner you’ve hosted or plan the next one. Guests and dishes you type are saved as you go, so they’re there next time.",
                actionTitle: "Plan a dinner", action: newDinner)
            Button { router.push(.addRecipes) } label: {
                Label("Add recipes from your cookbook", systemImage: "book")
            }
            .frame(maxWidth: .infinity)
        } else {
            planButton
            if let next = upcoming.first {
                SectionTitle("Next up")
                NavigationLink(value: Route.event(next.id)) { NextDinnerCard(event: next) }
                    .buttonStyle(.plain)
                if upcoming.count > 1 {
                    SectionTitle("Also coming up")
                    ForEach(upcoming.dropFirst()) { e in
                        NavigationLink(value: Route.event(e.id)) { EventCard(event: e) }.buttonStyle(.plain)
                    }
                }
            }
            SectionTitle("Recent")
            if recent.isEmpty {
                Text("Nothing yet.").foregroundStyle(Palette.muted)
            }
            ForEach(recent) { e in
                NavigationLink(value: Route.event(e.id)) { EventCard(event: e) }.buttonStyle(.plain)
            }
        }
    }

    private var planButton: some View {
        Button(action: newDinner) {
            Label("Plan a dinner", systemImage: "plus.circle.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .padding(.top, 4)
    }

    private func newDinner() {
        let e = DinnerEvent(date: store.today)
        store.save(e)
        router.push(.event(e.id))
    }
}

/// The next dinner, large: who's coming, the menu and any allergy flags.
struct NextDinnerCard: View {
    @Environment(DinnerStore.self) private var store
    let event: DinnerEvent

    var body: some View {
        let check = autocheck(store.state, event)
        let guests = event.guestIds.compactMap(store.guest)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(DateText.relative(event.date, today: store.today).uppercased())
                        .font(.caption.weight(.bold)).kerning(1.2).foregroundStyle(Palette.ochreInk)
                    Text(event.displayTitle).font(.display(.title2)).foregroundStyle(Palette.ink)
                }
                Spacer()
                if let t = displayTime(event.time) { Text(t).font(.headline).foregroundStyle(Palette.pine) }
            }
            if !guests.isEmpty {
                Label(joinNames(guests.map(\.name)), systemImage: "person.2.fill").font(.subheadline).foregroundStyle(Palette.ink)
            }
            let menu = sortedMenu(store.state, event).map { store.recipeName($0.dishId) }
            if !menu.isEmpty {
                Label(menu.joined(separator: " · "), systemImage: "menucard").font(.subheadline).foregroundStyle(Palette.muted)
            }
            if !check.allergies.isEmpty {
                ForEach(Array(check.allergies.enumerated()), id: \.offset) { _, c in
                    TagView(flag: .allergy, text: "\(c.guest.name) · \(c.term) in \(c.dish.name)")
                }
            } else {
                let allergic = guests.filter { !$0.allergies.isEmpty }
                if !allergic.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(allergic) { g in TagView(flag: .allergy, text: "\(g.name): \(g.allergies.joined(separator: ", "))") }
                    }
                }
            }
        }
        .card(padding: 18)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(Palette.ochre).frame(width: 4).padding(.vertical, 18)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the dinner")
    }
}

/// One dinner in a list: date, occasion, guests and menu.
struct EventCard: View {
    @Environment(DinnerStore.self) private var store
    let event: DinnerEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(DateText.short(event.date).uppercased()).font(.caption.weight(.bold)).kerning(0.6).foregroundStyle(Palette.ochreInk)
                Spacer()
                if isPlanned(event, today: store.today) { TagView(flag: .planned, text: "Planned") }
            }
            Text(event.displayTitle).font(.display(.headline)).foregroundStyle(Palette.ink).lineLimit(2)
            line("Guests", event.guestIds.map(store.guestName).joined(separator: ", "))
            line("Menu", sortedMenu(store.state, event).map { store.recipeName($0.dishId) }.joined(separator: ", "))
        }
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label.uppercased()).font(.caption2.weight(.bold)).kerning(0.8).foregroundStyle(Palette.muted).frame(width: 52, alignment: .leading)
            Text(value.isEmpty ? "None yet" : value).font(.subheadline).foregroundStyle(value.isEmpty ? Palette.muted : Palette.ink).lineLimit(2)
        }
    }
}

struct SearchResultsView: View {
    @Environment(DinnerStore.self) private var store
    let query: String

    var body: some View {
        let r = search(store.state, query)
        if r.isEmpty {
            EmptyStateView(symbol: "magnifyingglass", title: "No matches", message: "Nothing matches “\(query)”. Try a guest’s name, a dish, a drink or a word from your notes.")
        }
        if !r.guests.isEmpty {
            SectionTitle("Guests", trailing: "\(r.guests.count)")
            ForEach(r.guests) { g in
                NavigationLink(value: Route.guest(g.id)) { GuestSummaryCard(guest: g) }.buttonStyle(.plain)
            }
        }
        if !r.recipes.isEmpty {
            SectionTitle("Recipes", trailing: "\(r.recipes.count)")
            ForEach(r.recipes) { d in
                NavigationLink(value: Route.recipe(d.id)) { RecipeHistoryCard(recipe: d) }.buttonStyle(.plain)
            }
        }
        if !r.events.isEmpty {
            SectionTitle("Dinners", trailing: "\(r.events.count)")
            ForEach(r.events) { e in
                NavigationLink(value: Route.event(e.id)) { EventCard(event: e) }.buttonStyle(.plain)
            }
        }
    }
}

/// A guest in search results: preferences, then every visit with its menu.
struct GuestSummaryCard: View {
    @Environment(DinnerStore.self) private var store
    let guest: Guest

    var body: some View {
        let hist = guestHistory(store.state, guestId: guest.id)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(guest.name).font(.headline).foregroundStyle(Palette.ink)
                Text(visitSummary(hist, today: store.today)).font(.footnote).foregroundStyle(Palette.muted)
            }
            if !PreferenceTags.isEmpty(guest) { PreferenceTags(guest: guest) }
            if !guest.notes.isEmpty { Text(guest.notes).font(.subheadline).foregroundStyle(Palette.muted) }
            ForEach(hist.prefix(4)) { e in
                HStack(alignment: .firstTextBaseline) {
                    Text(DateText.short(e.date)).font(.footnote.weight(.semibold)).frame(width: 110, alignment: .leading)
                    Text(sortedMenu(store.state, e).map { store.recipeName($0.dishId) }.joined(separator: ", "))
                        .font(.footnote).foregroundStyle(Palette.muted).lineLimit(2)
                }
            }
        }
        .card(padding: 14)
    }
}

/// A recipe in search results: when it was served, to whom, and with what.
struct RecipeHistoryCard: View {
    @Environment(DinnerStore.self) private var store
    let recipe: Recipe

    var body: some View {
        let hist = dishHistory(store.state, dishId: recipe.id)
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(recipe.name).font(.headline).foregroundStyle(Palette.ink)
                Text([recipe.course, "served \(plural(hist.count, "time"))"].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
            ForEach(Array(hist.prefix(4).enumerated()), id: \.offset) { _, h in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(DateText.short(h.event.date)).font(.footnote.weight(.semibold))
                        ReceptionTag(reception: h.entry.reception)
                    }
                    Text("To \(h.guests.map(\.name).joined(separator: ", "))").font(.footnote).foregroundStyle(Palette.muted)
                }
            }
        }
        .card(padding: 14)
    }
}

/// "3 visits, last Sat 4 Oct 2026 · 1 planned"
func visitSummary(_ events: [DinnerEvent], today: String) -> String {
    let past = events.filter { !isPlanned($0, today: today) }
    let planned = events.count - past.count
    var parts = [past.isEmpty ? "never visited" : "\(plural(past.count, "visit")), last \(DateText.short(past[0].date))"]
    if planned > 0 { parts.append("\(planned) planned") }
    return parts.joined(separator: " · ")
}
