import SwiftUI
import DinnerKit

/// Plan a dinner or record one: date, guests (with a briefing on each), the menu with the planning check,
/// how each dish went, notes, calendar and sharing. Everything saves as you go.
struct EventEditorView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let eventID: String

    @State private var draft: DinnerEvent?
    @State private var pickingGuest = false
    @State private var pickingDish = false
    @State private var newDishCourse = ""
    @State private var showingMenuCard = false
    @State private var showingCalendar = false
    @State private var confirmDelete = false
    @State private var saveTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let draft {
                form(draft)
            } else if store.event(eventID) == nil {
                EmptyStateView(symbol: "questionmark.circle", title: "Dinner not found", message: "It may have been deleted on another device.")
            } else {
                ProgressView()
            }
        }
        .birchBackground()
        .onAppear { draft = store.event(eventID) ?? draft } // pick up dishes added from "Find dishes"
        .onDisappear(perform: finish)
    }

    // MARK: - form

    private func form(_ ev: DinnerEvent) -> some View {
        let check = autocheck(store.state, ev)
        let guests = ev.guestIds.compactMap(store.guest)
        return Form {
            Section {
                TextField("Occasion, e.g. Book club dinner", text: binding(\.title))
                    .font(.display(.title3))
                    .accessibilityIdentifier("event.title")
                DatePicker("Date", selection: dateBinding, displayedComponents: .date)
                Toggle("Set a time", isOn: hasTimeBinding)
                if !ev.time.isEmpty {
                    DatePicker("Time", selection: timeBinding, displayedComponents: .hourAndMinute)
                }
            }

            Section {
                ForEach(guests) { g in
                    GuestBriefing(guest: g, event: ev)
                        .swipeActions { Button(role: .destructive) { removeGuest(g.id) } label: { Label("Remove", systemImage: "person.badge.minus") } }
                        .contextMenu { Button(role: .destructive) { removeGuest(g.id) } label: { Label("Remove from this dinner", systemImage: "person.badge.minus") } }
                }
                Button { pickingGuest = true } label: { Label("Add a guest", systemImage: "person.badge.plus") }
                    .accessibilityIdentifier("event.addGuest")
            } header: {
                Text("Guests")
            } footer: {
                if !guests.isEmpty { Text("Swipe a guest to take them off this dinner.") }
            }

            Section {
                if !check.isEmpty { PlanningCheckView(check: check) }
                ForEach(sortedMenu(store.state, ev), id: \.dishId) { entry in
                    MenuRow(entry: entry, event: ev, guests: guests,
                            onChange: { updated in update { e in if let i = e.dishes.firstIndex(where: { $0.dishId == updated.dishId }) { e.dishes[i] = updated } } },
                            onRemove: { removeDish(entry.dishId) })
                }
                Button { pickingDish = true } label: { Label("Add a dish", systemImage: "plus.circle") }
                    .accessibilityIdentifier("event.addDish")
                if !guests.isEmpty {
                    NavigationLink(value: Route.plan(ev.id)) { Label("Find dishes for these guests", systemImage: "sparkle.magnifyingglass") }
                }
                if !ev.dishes.isEmpty {
                    NavigationLink(value: Route.shopping(ev.id)) {
                        Label("Shopping list", systemImage: "cart")
                            .badge(remainingToBuy(store.state, ev))
                    }
                    Button { showingMenuCard = true } label: { Label("Share the menu with guests", systemImage: "square.and.arrow.up") }
                }
            } header: {
                HStack {
                    Text("Menu")
                    Spacer()
                    NavigationLink(value: Route.help("plan")) { Image(systemName: "questionmark.circle") }
                        .accessibilityLabel("How planning works")
                }
            } footer: {
                Text("Allergy and dislike flags match dish names, main ingredients and listed ingredients only, so always double-check anything serious.")
            }

            Section("Notes") {
                labeledField("Drinks served", \.beverages, prompt: "Prosecco on arrival, Rioja with the lamb")
                labeledField("What worked", \.worked)
                labeledField("What didn’t", \.didnt)
                labeledField("Other notes", \.notes)
            }

            Section {
                Button { showingCalendar = true } label: { Label("Add to Calendar", systemImage: "calendar.badge.plus") }
                Link(destination: googleCalendarURL(store.state, ev)) { Label("Add to Google Calendar", systemImage: "globe") }
            } header: {
                Text("Calendar")
            } footer: {
                Text(ev.time.isEmpty ? "No time set, so it’s added as an all-day event. The guest list, menu and allergies go in the notes."
                                     : "Added as a three-hour event, with the guest list, menu and allergies in the notes.")
            }

            Section {
                Button("Delete this dinner", role: .destructive) { confirmDelete = true }
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(ev.title.isEmpty ? DateText.short(ev.date) : ev.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $pickingGuest) {
            NamePicker(title: "Add a guest", prompt: "Type a name", items: store.state.guests, excluded: ev.guestIds,
                       detail: { g in lastHereText(g.id, ev) },
                       createLabel: { "Add “\($0)” as a new guest" },
                       onPick: { addGuest($0.id) },
                       onCreate: { name in
                           let g = store.createGuest(named: name)
                           addGuest(g.id)
                           store.toast = "Added \(g.name) to your guests"
                       })
        }
        .sheet(isPresented: $pickingDish) {
            NamePicker(title: "Add a dish", prompt: "Type a dish", items: store.liveRecipes, excluded: ev.dishes.map(\.dishId),
                       detail: { $0.course },
                       createLabel: { "Add “\($0)” as a new recipe" },
                       onPick: { addDish($0.id) },
                       onCreate: { name in
                           let r = store.createRecipe(named: name)
                           addDish(r.id)
                           store.toast = "Added \(r.name) to the family recipes"
                       })
        }
        .sheet(isPresented: $showingMenuCard) { MenuCardSheet(event: ev) }
        .sheet(isPresented: $showingCalendar) {
            CalendarEventSheet(event: ev, state: store.state)
                .ignoresSafeArea()
        }
        .confirmationDialog("Delete this dinner?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                saveTask?.cancel()
                store.delete(event: ev.id)
                draft = nil
                dismiss()
            }
        } message: {
            Text("This can’t be undone.")
        }
    }

    private func labeledField(_ label: String, _ key: WritableKeyPath<DinnerEvent, String>, prompt: String = "") -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Palette.muted)
            TextField(prompt, text: binding(key), axis: .vertical).lineLimit(1...6)
        }
    }

    private func lastHereText(_ guestId: String, _ ev: DinnerEvent) -> String {
        guard let last = lastPast(guestHistory(store.state, guestId: guestId, excluding: ev.id), today: store.today) else { return "" }
        return "Last here \(DateText.short(last.date))"
    }

    // MARK: - editing

    private func binding(_ key: WritableKeyPath<DinnerEvent, String>) -> Binding<String> {
        Binding(get: { draft?[keyPath: key] ?? "" }, set: { v in update(debounced: true) { $0[keyPath: key] = v } })
    }

    private var dateBinding: Binding<Date> {
        Binding(get: { draft.flatMap { DateText.date($0.date) } ?? Date() },
                set: { d in update { $0.date = isoDay(d) } })
    }

    private var hasTimeBinding: Binding<Bool> {
        Binding(get: { !(draft?.time.isEmpty ?? true) }, set: { on in update { $0.time = on ? "19:00" : "" } })
    }

    private var timeBinding: Binding<Date> {
        Binding(get: {
            let p = (draft?.time ?? "19:00").split(separator: ":").compactMap { Int($0) }
            return Calendar.current.date(from: DateComponents(hour: p.first ?? 19, minute: p.count > 1 ? p[1] : 0)) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            update { $0.time = String(format: "%02d:%02d", c.hour ?? 19, c.minute ?? 0) }
        })
    }

    /// Changes the draft and saves: at once for choices, after a pause for typing.
    private func update(debounced: Bool = false, _ change: (inout DinnerEvent) -> Void) {
        guard var d = draft else { return }
        change(&d)
        draft = d
        saveTask?.cancel()
        if debounced {
            saveTask = Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                store.save(d)
            }
        } else {
            store.save(d)
        }
    }

    private func addGuest(_ id: String) { update { if !$0.guestIds.contains(id) { $0.guestIds.append(id) } } }
    private func removeGuest(_ id: String) { update { $0.guestIds.removeAll { $0 == id } } }
    private func addDish(_ id: String) { update { if !$0.dishes.contains(where: { $0.dishId == id }) { $0.dishes.append(MenuEntry(dishId: id)) } } }
    private func removeDish(_ id: String) { update { $0.dishes.removeAll { $0.dishId == id } } }

    /// Saves anything typed. (A dinner opened but never filled in is tidied away by the lists: see pruneEmptyEvents.)
    private func finish() {
        saveTask?.cancel()
        guard let d = draft, store.event(d.id) != nil, d != store.event(d.id) else { return }
        store.save(d)
    }
}

// MARK: - guest briefing

/// What to remember about a guest coming to this dinner: preferences, favourites, and last time's menu.
struct GuestBriefing: View {
    @Environment(DinnerStore.self) private var store
    let guest: Guest
    let event: DinnerEvent

    var body: some View {
        let prior = guestHistory(store.state, guestId: guest.id, excluding: event.id).filter { !isPlanned($0, today: store.today) && $0.date <= event.date }
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: Route.guest(guest.id)) {
                Text(guest.name).font(.headline).foregroundStyle(Palette.ink)
            }
            if PreferenceTags.isEmpty(guest) {
                Text("No preferences recorded yet.").font(.footnote).foregroundStyle(Palette.muted)
            } else {
                PreferenceTags(guest: guest)
            }
            if !guest.notes.isEmpty { Text(guest.notes).font(.footnote).foregroundStyle(Palette.muted) }
            if !guest.favorites.isEmpty {
                Label(guest.favorites.map(store.recipeName).joined(separator: ", "), systemImage: "heart.fill")
                    .font(.footnote).foregroundStyle(Palette.likeInk)
            }
            Group {
                if let last = prior.first {
                    Text("\(plural(prior.count, "previous visit")). Last: \(DateText.short(last.date)), \(sortedMenu(store.state, last).map { store.recipeName($0.dishId) }.joined(separator: ", ").ifEmpty("no menu recorded"))")
                } else {
                    Text("First visit")
                }
            }
            .font(.footnote).foregroundStyle(Palette.muted)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - planning check

struct PlanningCheckView: View {
    @Environment(DinnerStore.self) private var store
    let check: PlanningCheck

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(check.conflicts.enumerated()), id: \.offset) { _, c in
                callout(c.kind == .allergy ? .allergy : .dislike,
                        title: c.kind == .allergy ? "Allergy" : "Dislike",
                        text: "\(c.guest.name): \(c.term) · \(c.dish.name)")
            }
            ForEach(Array(check.served.filter(\.favorite).enumerated()), id: \.offset) { _, s in
                callout(.favorite, title: "\(s.guest.name)’s favourite", text: "\(s.dish.name) · \(lastHad(s.events))")
            }
            ForEach(Array(check.served.filter { !$0.favorite }.enumerated()), id: \.offset) { _, s in
                callout(.served, title: "Served before", text: "\(s.dish.name) to \(s.guest.name): \(s.events.map { DateText.short($0.date) }.joined(separator: "; "))")
            }
            Text("Serving something again is fine. This is just so you know.")
                .font(.caption).foregroundStyle(Palette.muted)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private func lastHad(_ events: [DinnerEvent]) -> String {
        guard let last = lastPast(events, today: store.today) else { return "not served to them yet" }
        return "last had \(DateText.short(last.date))"
    }

    private func callout(_ flag: Flag, title: String, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: flag.symbol)
            (Text(title).bold() + Text("  ") + Text(text))
        }
        .font(.subheadline)
        .foregroundStyle(flag.ink)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(flag.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - one dish on the menu

struct MenuRow: View {
    @Environment(DinnerStore.self) private var store
    let entry: MenuEntry
    let event: DinnerEvent
    let guests: [Guest]
    let onChange: (MenuEntry) -> Void
    let onRemove: () -> Void
    @State private var note = ""

    var body: some View {
        let recipe = store.recipe(entry.dishId)
        let allFav = !guests.isEmpty && guests.allSatisfy { isFavorite($0, entry.dishId) }
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                NavigationLink(value: Route.recipe(entry.dishId)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(recipe?.name ?? "Removed dish").font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
                        if let c = recipe?.course, !c.isEmpty { Text(c).font(.caption).foregroundStyle(Palette.muted) }
                    }
                }
            }
            HStack(spacing: 12) {
                Picker("How did it go?", selection: Binding(get: { entry.reception }, set: { r in var e = entry; e.reception = r; onChange(e) })) {
                    Text("How did it go?").tag(Reception.none)
                    ForEach([Reception.hit, .ok, .miss], id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                Spacer()
                if !guests.isEmpty {
                    Button {
                        let on = store.toggleFavorite(dishId: entry.dishId, forEveryoneAt: event)
                        let who = guests.count == 1 ? guests[0].name : "everyone here"
                        store.toast = on ? "Saved as \(who)’s favourite" : "Removed from favourites"
                    } label: {
                        Image(systemName: allFav ? "heart.fill" : "heart").foregroundStyle(allFav ? Palette.likeInk : Palette.muted)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(allFav ? "Remove from favourites" : "Mark as \(guests.count == 1 ? guests[0].name + "’s" : "everyone’s") favourite")
                }
                Button(role: .destructive, action: onRemove) { Image(systemName: "minus.circle") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Remove \(recipe?.name ?? "dish") from the menu")
            }
            TextField("Note (optional)", text: $note)
                .font(.footnote)
                .onSubmit { commitNote() }
                .onChange(of: note) { _, _ in commitNoteSoon() }
        }
        .padding(.vertical, 4)
        .onAppear { note = entry.note }
    }

    @State private var noteTask: Task<Void, Never>?
    private func commitNoteSoon() {
        noteTask?.cancel()
        noteTask = Task {
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            commitNote()
        }
    }

    private func commitNote() {
        guard note != entry.note else { return }
        var e = entry
        e.note = note
        onChange(e)
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
