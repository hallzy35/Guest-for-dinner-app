import SwiftUI
import DinnerKit

/// How the recipe index is set up. Kept while the app is open, so leaving a recipe and coming back keeps your place.
@MainActor
@Observable
final class IndexSettings {
    static let shared = IndexSettings()
    var mode: IndexMode = .category
    var asTable = false
    var filters = DishFilters()
    var sort: ColumnSort?
}

struct RecipesView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(Router.self) private var router
    @State private var settings = IndexSettings.shared
    @State private var showingFilters = false

    var body: some View {
        @Bindable var settings = settings
        RecipeIndexList(recipes: store.liveRecipes, settings: settings, plan: nil)
            .navigationTitle("Recipes")
            .searchable(text: $settings.filters.q, prompt: "Name, ingredient, source…")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: Route.addRecipes) { Label("Add recipes", systemImage: "plus") }
                        .accessibilityIdentifier("recipes.add")
                }
                ToolbarItemGroup(placement: .secondaryAction) { IndexToolbarItems(settings: settings, showingFilters: $showingFilters) }
            }
            .sheet(isPresented: $showingFilters) { FiltersSheet(settings: settings, recipes: store.liveRecipes) }
            .refreshable { await store.recipeSync?.refresh() }
    }
}

struct IndexToolbarItems: View {
    @Bindable var settings: IndexSettings
    @Binding var showingFilters: Bool
    var body: some View {
        Picker("View", selection: $settings.asTable) {
            Label("Cards", systemImage: "square.grid.2x2").tag(false)
            Label("Index", systemImage: "list.bullet.rectangle").tag(true)
        }
        Button { showingFilters = true } label: {
            Label(settings.filters.activeCount > 0 ? "Filters (\(settings.filters.activeCount))" : "Filters", systemImage: "line.3.horizontal.decrease.circle")
        }
    }
}

/// What the plan mode needs to know: the dinner, and each dish's fit for its guests.
struct PlanContext {
    let event: DinnerEvent
    let suitability: [String: Suitability]
    var hideServed: Bool
    var hideClash: Bool
    let onAdd: (Recipe) -> Void
}

/// The recipe index, shared by the Recipes tab and "Find dishes for these guests".
struct RecipeIndexList: View {
    @Environment(DinnerStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    let recipes: [Recipe]
    @Bindable var settings: IndexSettings
    let plan: PlanContext?

    var body: some View {
        let favourites = planFavourites
        let groups = buildIndex(planCandidates, mode: settings.mode, filters: settings.filters)
        let total = groups.reduce(0) { $0 + $1.items.count } + favourites.count
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12, pinnedViews: []) {
                modePicker
                if total == 0 {
                    EmptyStateView(symbol: "book.closed", title: recipes.isEmpty ? "No recipes yet" : "No matches",
                                   message: recipes.isEmpty ? "Add recipes from Settings or the + button, or type a dish into a dinner’s menu."
                                       : plan != nil ? "Try turning off one of the “Hide” switches above." : "Try a different search or clear the filters.")
                } else {
                    Text(plural(total, "recipe")).font(.footnote).foregroundStyle(Palette.muted)
                }
                if !favourites.isEmpty {
                    SectionTitle("♥ Favourites of these guests", trailing: "\(favourites.count)")
                    section(favourites)
                }
                ForEach(groups) { g in
                    if !g.heading.isEmpty { SectionTitle(indexHeading(g.heading, mode: settings.mode), trailing: "\(g.items.count)") }
                    section(g.items)
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 32)
        }
        .birchBackground()
    }

    private var modePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(IndexMode.allCases) { mode in
                    Button { settings.mode = mode } label: {
                        Text(mode.label).font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .foregroundStyle(settings.mode == mode ? Palette.onPine : Palette.ink)
                            .background(settings.mode == mode ? Palette.pine : Palette.field, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(settings.mode == mode ? .isSelected : [])
                }
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func section(_ items: [Recipe]) -> some View {
        if settings.asTable {
            IndexTable(items: items, settings: settings, compact: sizeClass == .compact, plan: plan)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
                ForEach(items) { r in
                    VStack(spacing: 0) {
                        NavigationLink(value: Route.recipe(r.id)) { RecipeTile(recipe: r, favouriteNote: favouriteNote(r)) }
                            .buttonStyle(.plain)
                        if let plan { AddToMenuButton(recipe: r, plan: plan).padding(.top, 6) }
                    }
                }
            }
        }
    }

    // MARK: plan mode

    /// Dishes for the main list: in plan mode, without favourites (shown above) and anything hidden by the switches.
    private var planCandidates: [Recipe] {
        guard let plan else { return recipes }
        return recipes.filter { r in
            guard let s = plan.suitability[r.id] else { return true }
            if !s.favOf.isEmpty { return false }
            if plan.hideServed && !s.servedTo.isEmpty { return false }
            if plan.hideClash && !s.conflicts.isEmpty { return false }
            return true
        }
    }

    /// The guests' favourites, longest since last had at the top. A clash with an allergy or dislike still hides them.
    private var planFavourites: [Recipe] {
        guard let plan else { return [] }
        let favs = recipes.filter { r in
            guard let s = plan.suitability[r.id], !s.favOf.isEmpty else { return false }
            return !(plan.hideClash && !s.conflicts.isEmpty)
        }
        let lastDate = { (r: Recipe) -> String in
            plan.suitability[r.id]!.favOf.map { lastPast($0.events, today: store.today)?.date ?? "" }.min() ?? ""
        }
        return filterDishes(favs, settings.filters).sorted { lastDate($0) < lastDate($1) }
    }

    private func favouriteNote(_ r: Recipe) -> String? {
        guard let s = plan?.suitability[r.id], !s.favOf.isEmpty else { return nil }
        return s.favOf.map { f in
            let last = lastPast(f.events, today: store.today).map { "last had \(DateText.short($0.date))" } ?? "not served to them yet"
            return "♥ \(f.guest.name)’s favourite · \(last)"
        }.joined(separator: "\n")
    }
}

struct AddToMenuButton: View {
    let recipe: Recipe
    let plan: PlanContext
    var body: some View {
        let onMenu = plan.event.dishes.contains { $0.dishId == recipe.id }
        Button { plan.onAdd(recipe) } label: {
            Label(onMenu ? "On the menu" : "Add to menu", systemImage: onMenu ? "checkmark" : "plus")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(onMenu)
        .accessibilityLabel(onMenu ? "\(recipe.name) is on the menu" : "Add \(recipe.name) to the menu")
    }
}

/// A recipe as a card in the index.
struct RecipeTile: View {
    @Environment(DinnerStore.self) private var store
    let recipe: Recipe
    var favouriteNote: String?

    var body: some View {
        let served = dishHistory(store.state, dishId: recipe.id).count
        VStack(alignment: .leading, spacing: 6) {
            Text(recipe.name).font(.display(.headline)).foregroundStyle(Palette.ink).multilineTextAlignment(.leading).lineLimit(2)
            let meta = (norm(recipe.category) == norm(recipe.course) ? [recipe.course] : [recipe.category, recipe.course]).filter { !$0.isEmpty }.joined(separator: " · ")
            if !meta.isEmpty { Text(meta).font(.caption).foregroundStyle(Palette.muted) }
            if !recipe.mainIngredient.isEmpty { Text(recipe.mainIngredient).font(.subheadline).foregroundStyle(Palette.ink) }
            Spacer(minLength: 0)
            HStack(spacing: 10) {
                StarsView(stars: recipe.stars)
                if !recipe.total.isEmpty { Label(recipe.total, systemImage: "timer").font(.caption).foregroundStyle(Palette.muted) }
                Spacer()
                Text(served > 0 ? "served \(plural(served, "time"))" : "not served yet").font(.caption).foregroundStyle(Palette.muted)
            }
            if let favouriteNote { Text(favouriteNote).font(.caption.weight(.medium)).foregroundStyle(Palette.likeInk) }
        }
        .frame(minHeight: 110, alignment: .topLeading)
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// The index as rows, laid out like the printed cookbook's index pages. Tap a column heading to sort each
/// section by it; tap again to reverse.
struct IndexTable: View {
    @Environment(DinnerStore.self) private var store
    let items: [Recipe]
    @Bindable var settings: IndexSettings
    let compact: Bool
    let plan: PlanContext?

    private var columns: [SortColumn] { compact ? [.name, .total, .stars] : SortColumn.allCases }

    var body: some View {
        let rows = settings.sort.map { sortDishes(items, by: $0.column, ascending: $0.ascending) } ?? items
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(columns) { c in header(c) }
                if plan != nil { Spacer().frame(width: 60) }
            }
            .padding(.vertical, 8).padding(.horizontal, 12)
            .background(Palette.field)
            ForEach(rows) { r in
                HStack(spacing: 8) {
                    ForEach(columns) { c in cell(c, r) }
                    if let plan {
                        let onMenu = plan.event.dishes.contains { $0.dishId == r.id }
                        Button(onMenu ? "✓" : "Add") { plan.onAdd(r) }.buttonStyle(.bordered).controlSize(.small).disabled(onMenu).frame(width: 60)
                    }
                }
                .padding(.vertical, 10).padding(.horizontal, 12)
                .overlay(alignment: .bottom) { Divider() }
            }
        }
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func width(_ c: SortColumn) -> CGFloat? {
        switch c {
        case .name: return nil
        case .mainIngredient: return 150
        case .total: return 52
        case .style, .complexity, .category: return 72
        case .stars: return 52
        }
    }

    private func header(_ c: SortColumn) -> some View {
        let on = settings.sort?.column == c
        return Button { settings.sort = ColumnSort.tapped(c, current: settings.sort) } label: {
            HStack(spacing: 2) {
                Text(c.label).lineLimit(1)
                if on { Image(systemName: settings.sort!.ascending ? "chevron.up" : "chevron.down").imageScale(.small) }
            }
            .font(.caption.weight(.bold))
            .foregroundStyle(on ? Palette.pine : Palette.muted)
            .frame(maxWidth: width(c) == nil ? .infinity : width(c), alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort by \(c.label)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder
    private func cell(_ c: SortColumn, _ r: Recipe) -> some View {
        Group {
            switch c {
            case .name:
                NavigationLink(value: Route.recipe(r.id)) { Text(r.name).foregroundStyle(Palette.pine).multilineTextAlignment(.leading) }
            case .mainIngredient: Text(r.mainIngredient.ifEmpty("—")).foregroundStyle(Palette.muted).lineLimit(1)
            case .total: Text(r.total.ifEmpty("—"))
            case .style: Text(r.style == 0 ? "—" : "\(r.style)")
            case .complexity: Text(r.complexity == 0 ? "—" : "\(r.complexity)")
            case .category: Text(r.categoryNumber.map(String.init) ?? "—")
            case .stars: Text(r.stars == 0 ? "—" : r.stars.formatted())
            }
        }
        .font(.subheadline)
        .monospacedDigit()
        .frame(maxWidth: width(c) == nil ? .infinity : width(c), alignment: .leading)
    }
}

struct FiltersSheet: View {
    @Bindable var settings: IndexSettings
    let recipes: [Recipe]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let people = contributors(recipes)
        let cuisines = Array(Set(recipes.map(\.cuisine).filter { !$0.isEmpty })).sorted(by: nameLess)
        NavigationStack {
            Form {
                Picker("Added by", selection: $settings.filters.addedBy) {
                    Text("Anyone").tag(String?.none)
                    ForEach(people) { p in
                        Text("\(p.name.ifEmpty("No name given")) (\(p.count))").tag(String?.some(p.name))
                    }
                }
                .accessibilityIdentifier("filters.addedBy")
                Picker("Category", selection: $settings.filters.category) {
                    Text("Any").tag("")
                    ForEach(categories, id: \.self) { Text($0).tag($0) }
                }
                Picker("Course", selection: $settings.filters.course) {
                    Text("Any").tag("")
                    ForEach(courses, id: \.self) { Text($0).tag($0) }
                }
                Picker("Cooking style", selection: $settings.filters.cuisine) {
                    Text("Any").tag("")
                    ForEach(cuisines, id: \.self) { Text($0).tag($0) }
                }
                Picker("Style", selection: $settings.filters.style) {
                    Text("Any").tag(0)
                    ForEach(1...3, id: \.self) { Text("\($0) · \(styles[$0]!)").tag($0) }
                }
                Picker("Complexity", selection: $settings.filters.complexity) {
                    Text("Any").tag(0)
                    ForEach(1...3, id: \.self) { Text("\($0) · \(complexities[$0]!)").tag($0) }
                }
                Picker("Stars", selection: $settings.filters.minStars) {
                    Text("Any").tag(0.0)
                    ForEach([5, 4.5, 4, 3.5, 3], id: \.self) { Text("\($0.formatted())+").tag($0) }
                }
                Picker("Total time", selection: $settings.filters.maxMinutes) {
                    Text("Any").tag(0)
                    Text("Up to 15 min").tag(15)
                    Text("Up to 30 min").tag(30)
                    Text("Up to 45 min").tag(45)
                    Text("Up to 1 hour").tag(60)
                    Text("Up to 2 hours").tag(120)
                }
                Section {
                    Button("Clear filters") { settings.filters = settings.filters.cleared() }
                } footer: {
                    Text("Time limits include recipes with no time listed."
                         + (people.contains { $0.name.isEmpty } ? " Recipes with no name were added before that person filled in their name in Settings." : ""))
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// "Find dishes for these guests": the index narrowed to dishes that suit everyone at the table.
struct PlanDishesView: View {
    @Environment(DinnerStore.self) private var store
    let eventID: String
    @State private var settings = IndexSettings()
    @State private var hideServed = true
    @State private var hideClash = true
    @State private var showingFilters = false

    var body: some View {
        if let ev = store.event(eventID) {
            let suit = dishSuitability(store.state, ev)
            let live = store.liveRecipes
            let hiddenServed = live.filter { (suit[$0.id]?.servedTo.isEmpty == false) && (suit[$0.id]?.favOf.isEmpty ?? true) }.count
            let hiddenClash = live.filter { suit[$0.id]?.conflicts.isEmpty == false }.count
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Choosing for \(joinNames(ev.guestIds.map(store.guestName)))").font(.display(.headline))
                    Toggle("Hide dishes any of them has had (\(hiddenServed))", isOn: $hideServed)
                    Toggle("Hide allergy or dislike clashes (\(hiddenClash))", isOn: $hideClash)
                    Text("\(plural(ev.dishes.count, "dish")) on the menu so far.").font(.footnote).foregroundStyle(Palette.muted)
                }
                .font(.subheadline)
                .tint(Palette.pine)
                .padding()
                .background(Palette.surface)
                RecipeIndexList(recipes: live, settings: settings,
                                plan: PlanContext(event: ev, suitability: suit, hideServed: hideServed, hideClash: hideClash, onAdd: { r in
                                    var e = ev
                                    guard !e.dishes.contains(where: { $0.dishId == r.id }) else { return }
                                    e.dishes.append(MenuEntry(dishId: r.id))
                                    store.save(e)
                                    store.toast = "Added \(r.name)"
                                }))
            }
            .navigationTitle("Find dishes")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $settings.filters.q, prompt: "Name, ingredient, source…")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NavigationLink(value: Route.help("find")) { Image(systemName: "questionmark.circle") }.accessibilityLabel("How this works")
                }
                ToolbarItemGroup(placement: .secondaryAction) { IndexToolbarItems(settings: settings, showingFilters: $showingFilters) }
            }
            .sheet(isPresented: $showingFilters) { FiltersSheet(settings: settings, recipes: live) }
        } else {
            EmptyStateView(symbol: "questionmark.circle", title: "Dinner not found", message: "It may have been deleted.")
        }
    }
}
