import SwiftUI
import DinnerKit

struct GuestsListView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(Router.self) private var router
    @State private var query = ""
    @State private var adding = false

    var body: some View {
        let q = norm(query)
        let guests = store.state.guests.filter { q.isEmpty || norm($0.name).contains(q) }.sorted { nameLess($0.name, $1.name) }
        List {
            if store.state.guests.isEmpty {
                EmptyStateView(symbol: "person.2.circle", title: "No guests yet",
                               message: "Add the people you cook for, or just type their names into a dinner: they’re saved for next time.",
                               actionTitle: "Add a guest") { adding = true }
                    .listRowBackground(Color.clear)
            }
            ForEach(guests) { g in
                NavigationLink(value: Route.guest(g.id)) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(g.name).font(.headline).foregroundStyle(Palette.ink)
                        Text(visitSummary(guestHistory(store.state, guestId: g.id), today: store.today)).font(.footnote).foregroundStyle(Palette.muted)
                        if !g.allergies.isEmpty || !g.dislikes.isEmpty {
                            FlowLayout(spacing: 5) {
                                ForEach(g.allergies, id: \.self) { TagView(flag: .allergy, text: $0) }
                                ForEach(g.dislikes, id: \.self) { TagView(flag: .dislike, text: $0) }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
                .listRowBackground(Palette.surface)
            }
        }
        .birchBackground()
        .navigationTitle("Guests")
        .searchable(text: $query, prompt: "Find a guest")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Label("Add a guest", systemImage: "person.badge.plus") }
            }
        }
        .alert("New guest", isPresented: $adding) {
            AddNameAlert(placeholder: "Name") { name in
                let g = store.createGuest(named: name)
                router.push(.guest(g.id), on: .guests)
            }
        }
    }
}

/// The text field and buttons of an "add by name" alert.
struct AddNameAlert: View {
    let placeholder: String
    let onAdd: (String) -> Void
    @State private var name = ""
    var body: some View {
        TextField(placeholder, text: $name).textInputAutocapitalization(.words)
        Button("Cancel", role: .cancel) {}
        Button("Add") { if !name.trimmingCharacters(in: .whitespaces).isEmpty { onAdd(name) } }
    }
}

struct GuestDetailView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let guestID: String

    @State private var draft: Guest?
    @State private var allergies = ""
    @State private var dislikes = ""
    @State private var addingFavorite = false
    @State private var merging = false
    @State private var mergeWith: Guest?
    @State private var confirmDelete = false
    @State private var saveTask: Task<Void, Never>?

    var body: some View {
        Group {
            if let g = draft { form(g) } else {
                EmptyStateView(symbol: "questionmark.circle", title: "Guest not found", message: "They may have been merged or deleted.")
            }
        }
        .birchBackground()
        .onAppear(perform: load)
        .onDisappear { saveNow() }
    }

    private func form(_ g: Guest) -> some View {
        let hist = guestHistory(store.state, guestId: g.id)
        return Form {
            Section {
                TextField("Name", text: field(\.name)).font(.display(.title3))
                LabeledContent {
                    TextField("e.g. G&T, dry white, no alcohol", text: field(\.drinks))
                } label: { Label("Drinks", systemImage: Flag.drink.symbol) }
                LabeledContent {
                    TextField("e.g. shellfish, tree nuts", text: $allergies).onChange(of: allergies) { _, v in update(debounced: true) { $0.allergies = splitList(v) } }
                } label: { Label("Allergies", systemImage: Flag.allergy.symbol).foregroundStyle(Palette.allergyInk) }
                LabeledContent {
                    TextField("e.g. mushrooms, coriander", text: $dislikes).onChange(of: dislikes) { _, v in update(debounced: true) { $0.dislikes = splitList(v) } }
                } label: { Label("Dislikes", systemImage: Flag.dislike.symbol) }
                LabeledContent {
                    TextField("e.g. anything chocolate", text: field(\.likes))
                } label: { Label("Loves", systemImage: Flag.like.symbol) }
                TextField("Partner, kids, dietary needs, where they like to sit…", text: field(\.notes), axis: .vertical).lineLimit(2...8)
            } footer: {
                Text("Separate allergies and dislikes with commas. They’re checked against every dish you plan. Changes save as you type.")
            }

            Section {
                ForEach(g.favorites, id: \.self) { id in
                    NavigationLink(value: Route.recipe(id)) {
                        VStack(alignment: .leading) {
                            Text(store.recipeName(id))
                            Text(lastHad(id)).font(.footnote).foregroundStyle(Palette.muted)
                        }
                    }
                }
                .onDelete { idx in update { $0.favorites.remove(atOffsets: idx) } }
                Button { addingFavorite = true } label: { Label("Add a favourite", systemImage: "heart") }
            } header: {
                Label("Favourite dishes", systemImage: "heart.fill")
            } footer: {
                Text("Favourites aren’t flagged as repeats. They’re suggested first when you plan a dinner for \(g.name.ifEmpty("them")).")
            }

            Section(hist.isEmpty ? "No visits yet" : "Visits (\(hist.count))") {
                ForEach(hist) { e in
                    NavigationLink(value: Route.event(e.id)) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(DateText.short(e.date)).font(.subheadline.weight(.semibold))
                                Spacer()
                                if isPlanned(e, today: store.today) { TagView(flag: .planned, text: "Planned") }
                            }
                            if !e.title.isEmpty { Text(e.title).font(.subheadline) }
                            Text(sortedMenu(store.state, e).map { store.recipeName($0.dishId) }.joined(separator: ", ").ifEmpty("No dishes recorded"))
                                .font(.footnote).foregroundStyle(Palette.muted)
                            let others = e.guestIds.filter { $0 != g.id }.map(store.guestName)
                            if !others.isEmpty { Text("With \(others.joined(separator: ", "))").font(.footnote).foregroundStyle(Palette.muted) }
                        }
                    }
                }
            }

            Section {
                Button { merging = true } label: { Label("Combine with a duplicate…", systemImage: "arrow.triangle.merge") }
            } footer: {
                Text("If \(g.name.ifEmpty("this guest")) is also listed under another name, combine the two. Visits and preferences are all kept.")
            }

            Section {
                Button("Delete guest", role: .destructive) { confirmDelete = true }.frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(g.name.ifEmpty("Guest"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $addingFavorite) {
            NamePicker(title: "Add a favourite", prompt: "Type a dish", items: store.liveRecipes, excluded: g.favorites,
                       detail: { $0.course }, onPick: { r in update { $0.favorites.append(r.id) } })
        }
        .sheet(isPresented: $merging) {
            NamePicker(title: "Combine with…", prompt: "The other name", items: store.state.guests, excluded: [g.id],
                       detail: { plural(guestHistory(store.state, guestId: $0.id).count, "visit") },
                       onPick: { other in DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { mergeWith = other } })
        }
        .confirmationDialog(mergeWith.map { "Combine \(g.name) and \($0.name)?" } ?? "", isPresented: Binding(get: { mergeWith != nil }, set: { if !$0 { mergeWith = nil } }),
                            titleVisibility: .visible) {
            if let other = mergeWith {
                Button("Keep “\(g.name)”") { merge(keep: g.id, drop: other.id) }
                Button("Keep “\(other.name)”") { merge(keep: other.id, drop: g.id) }
            }
        } message: {
            Text("They become one guest with every visit and preference. Which name should it keep?")
        }
        .confirmationDialog("Delete \(g.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                saveTask?.cancel()
                store.delete(guest: g.id)
                draft = nil
                dismiss()
            }
        } message: {
            Text("They’ll also be taken off \(plural(hist.count, "dinner")).")
        }
    }

    private func lastHad(_ dishId: String) -> String {
        guard let last = lastPast(servedEvents(store.state, guestId: guestID, dishId: dishId), today: store.today) else { return "Not served to them yet" }
        return "Last had \(DateText.short(last.date))"
    }

    private func load() {
        draft = store.guest(guestID)
        allergies = draft?.allergies.joined(separator: ", ") ?? ""
        dislikes = draft?.dislikes.joined(separator: ", ") ?? ""
    }

    private func field(_ key: WritableKeyPath<Guest, String>) -> Binding<String> {
        Binding(get: { draft?[keyPath: key] ?? "" }, set: { v in update(debounced: true) { $0[keyPath: key] = v } })
    }

    private func update(debounced: Bool = false, _ change: (inout Guest) -> Void) {
        guard var g = draft else { return }
        change(&g)
        draft = g
        saveTask?.cancel()
        if debounced {
            saveTask = Task {
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled else { return }
                saveNow()
            }
        } else {
            saveNow()
        }
    }

    private func saveNow() {
        saveTask?.cancel()
        guard let g = draft, !g.name.trimmingCharacters(in: .whitespaces).isEmpty, store.guest(g.id) != nil, g != store.guest(g.id) else { return }
        store.save(g)
    }

    private func merge(keep: String, drop: String) {
        saveNow()
        do {
            try store.mergeGuests(keep: keep, drop: drop)
            store.toast = "Combined"
            if keep != guestID { dismiss() } else { load() }
        } catch {
            store.toast = error.localizedDescription
        }
    }
}
