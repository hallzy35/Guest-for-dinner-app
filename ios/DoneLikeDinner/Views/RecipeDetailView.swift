import SwiftUI
import DinnerKit

/// A recipe card laid out like the chef's printed pages, then every time it was served.
struct RecipeDetailView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let recipeID: String

    @State private var editing = false
    @State private var merging = false
    @State private var mergeWith: Recipe?
    @State private var confirmRemove = false

    var body: some View {
        if let r = store.recipe(recipeID) {
            content(r)
        } else {
            EmptyStateView(symbol: "questionmark.circle", title: "Recipe not found", message: "It may have been removed.")
        }
    }

    private func content(_ r: Recipe) -> some View {
        let hist = dishHistory(store.state, dishId: r.id)
        let mine = store.canEdit(r)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                RecipeCard(recipe: r)
                if r.archived {
                    Label("Removed from the family recipes by its author. It’s kept so your past dinners still show it.", systemImage: "archivebox")
                        .font(.footnote).foregroundStyle(Palette.muted).card()
                }
                SectionTitle(hist.isEmpty ? "Not served yet" : "Served \(plural(hist.count, "time"))")
                ForEach(Array(hist.enumerated()), id: \.offset) { _, h in
                    NavigationLink(value: Route.event(h.event.id)) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(DateText.short(h.event.date)).font(.subheadline.weight(.semibold))
                                if !h.event.title.isEmpty { Text("· \(h.event.title)").font(.subheadline) }
                                ReceptionTag(reception: h.entry.reception)
                                Spacer()
                            }
                            Text("To \(h.guests.map(\.name).joined(separator: ", ").ifEmpty("nobody recorded"))").font(.footnote).foregroundStyle(Palette.muted)
                            if !h.otherDishes.isEmpty { Text("With \(h.otherDishes.map(\.name).joined(separator: ", "))").font(.footnote).foregroundStyle(Palette.muted) }
                            if !h.entry.note.isEmpty { Text(h.entry.note).font(.footnote.italic()) }
                        }
                        .foregroundStyle(Palette.ink)
                        .card(padding: 12)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .birchBackground()
        .navigationTitle(r.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if mine && !r.archived {
                    Button("Edit") { editing = true }.accessibilityIdentifier("recipe.edit")
                }
            }
            ToolbarItem(placement: .secondaryAction) {
                Menu {
                    Button { let copy = store.copy(recipe: r); router.push(.recipe(copy.id)) } label: { Label("Save my own copy", systemImage: "doc.on.doc") }
                    Button { merging = true } label: { Label("Combine with a duplicate…", systemImage: "arrow.triangle.merge") }
                    ShareLink(item: recipeText(r)) { Label("Share recipe", systemImage: "square.and.arrow.up") }
                    if mine && !r.archived {
                        Button(role: .destructive) { confirmRemove = true } label: { Label("Remove from family recipes", systemImage: "trash") }
                    }
                } label: { Label("More", systemImage: "ellipsis.circle") }
            }
        }
        .sheet(isPresented: $editing) { RecipeEditorView(recipe: r) }
        .sheet(isPresented: $merging) {
            NamePicker(title: "Combine with…", prompt: "The other recipe", items: store.liveRecipes, excluded: [r.id],
                       detail: { "served \(plural(dishHistory(store.state, dishId: $0.id).count, "time"))" },
                       onPick: { other in DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { mergeWith = other } })
        }
        .confirmationDialog(mergeWith.map { "Combine \(r.name) and \($0.name)?" } ?? "", isPresented: Binding(get: { mergeWith != nil }, set: { if !$0 { mergeWith = nil } }),
                            titleVisibility: .visible) {
            if let other = mergeWith {
                Button("Keep “\(r.name)”") { merge(keep: r.id, drop: other.id) }
                Button("Keep “\(other.name)”") { merge(keep: other.id, drop: r.id) }
            }
        } message: {
            Text("Your dinners and favourites move to the one you keep. Recipe cards you wrote are combined, and your duplicate is removed. A family member’s recipe stays as it is for them.")
        }
        .confirmationDialog("Remove \(r.name) from the family recipes?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                store.archive(recipe: r.id)
                dismiss()
            }
        } message: {
            Text("It disappears from everyone’s recipe book. Past dinners, yours and theirs, still show its name.")
        }
    }

    private func merge(keep: String, drop: String) {
        do {
            try store.mergeRecipes(keep: keep, drop: drop)
            store.toast = "Combined"
            if keep != recipeID { router.push(.recipe(keep)) }
        } catch {
            store.toast = error.localizedDescription
        }
    }

    private func recipeText(_ r: Recipe) -> String {
        var parts = [r.name]
        let times = [("Prep", r.prep), ("Cooking", r.cook), ("Total", r.total)].filter { !$0.1.isEmpty }.map { "\($0.0) \($0.1)" }
        if !times.isEmpty { parts.append(times.joined(separator: " · ")) }
        if !r.ingredients.isEmpty { parts.append("INGREDIENTS\n" + r.ingredients.map { isIngredientHeading($0) ? $0 : "• \($0)" }.joined(separator: "\n")) }
        if !r.instructions.isEmpty { parts.append("INSTRUCTIONS\n" + r.instructions) }
        if !r.notes.isEmpty { parts.append("NOTES\n" + r.notes) }
        if !r.source.isEmpty { parts.append("Source: \(r.source)") }
        return parts.joined(separator: "\n\n")
    }
}

/// The printed card: details on the left, ingredients and method, then the footer.
struct RecipeCard: View {
    @Environment(DinnerStore.self) private var store
    @Environment(\.horizontalSizeClass) private var sizeClass
    let recipe: Recipe

    var body: some View {
        let r = recipe
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(r.name).font(.display(.largeTitle, weight: .bold)).foregroundStyle(Palette.ink)
                HStack(spacing: 10) {
                    StarsView(stars: r.stars, size: .subheadline)
                    Text(store.authorLabel(r)).font(.footnote).foregroundStyle(Palette.muted)
                }
            }
            Rectangle().fill(Palette.ochre).frame(width: 56, height: 3)

            let layout = sizeClass == .regular ? AnyLayout(HStackLayout(alignment: .top, spacing: 28)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
            layout {
                VStack(alignment: .leading, spacing: 10) {
                    detail("Main ingredient", r.mainIngredient)
                    detail("Style", r.style == 0 ? "" : "\(r.style) · \(styles[r.style] ?? "")")
                    detail("Complexity", r.complexity == 0 ? "" : "\(r.complexity) · \(complexities[r.complexity] ?? "")")
                    detail("Category", r.categoryNumber.map { "\($0) · \(r.category)" } ?? "")
                    detail("Course", r.course)
                    HStack(spacing: 18) {
                        detail("Prep", r.prep)
                        detail("Cooking", r.cook)
                        detail("Total", r.total)
                    }
                    Text("Ingredients").font(.display(.title3)).padding(.top, 6)
                    VStack(alignment: .leading, spacing: 6) {
                        if r.ingredients.isEmpty { Text("None listed yet.").foregroundStyle(Palette.muted) }
                        ForEach(Array(r.ingredients.enumerated()), id: \.offset) { _, line in
                            if isIngredientHeading(line) {
                                Text(line).font(.caption.weight(.bold)).kerning(0.8).foregroundStyle(Palette.muted).padding(.top, 4)
                            } else {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Circle().fill(Palette.ochre).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
                                    Text(line)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.field.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                }
                .frame(maxWidth: sizeClass == .regular ? 320 : .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 10) {
                    Text("Instructions").font(.display(.title3))
                    if r.instructions.isEmpty { Text("None yet.").foregroundStyle(Palette.muted) }
                    ForEach(Array(r.instructions.components(separatedBy: "\n\n").filter { !$0.isEmpty }.enumerated()), id: \.offset) { i, step in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text("\(i + 1)").font(.display(.headline)).foregroundStyle(Palette.ochreInk).frame(width: 22, alignment: .trailing)
                            Text(step).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Divider()
            HStack(alignment: .top, spacing: 24) {
                detail("Cooking style", r.cuisine)
                detail("Source", r.source)
            }
            if !r.notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Chef’s notes").font(.display(.headline))
                    Text(r.notes).italic()
                }
            }
        }
        .foregroundStyle(Palette.ink)
        .card(padding: 22)
    }

    private func detail(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.uppercased()).font(.caption2.weight(.bold)).kerning(0.8).foregroundStyle(Palette.muted)
            Text(value.ifEmpty("—")).foregroundStyle(value.isEmpty ? Palette.muted : Palette.ink)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Edit a recipe card. Saves when you tap Done.
struct RecipeEditorView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var recipe: Recipe
    var title = "Edit recipe"
    var onSave: ((Recipe) -> Void)?
    @State private var ingredients = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $recipe.name).font(.display(.title3))
                    TextField("Main ingredient", text: $recipe.mainIngredient)
                    Picker("Category", selection: $recipe.category) {
                        Text("—").tag("")
                        ForEach(Array(categories.enumerated()), id: \.offset) { i, c in Text("\(i + 1) · \(c)").tag(c) }
                    }
                    Picker("Course", selection: $recipe.course) {
                        Text("—").tag("")
                        ForEach(courses, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Style", selection: $recipe.style) {
                        Text("—").tag(0)
                        ForEach(1...3, id: \.self) { Text("\($0) · \(styles[$0]!)").tag($0) }
                    }
                    Picker("Complexity", selection: $recipe.complexity) {
                        Text("—").tag(0)
                        ForEach(1...3, id: \.self) { Text("\($0) · \(complexities[$0]!)").tag($0) }
                    }
                    Picker("Stars", selection: $recipe.stars) {
                        Text("—").tag(0.0)
                        ForEach([0.5, 1, 1.5, 2, 2.5, 3, 3.5, 4, 4.5, 5], id: \.self) { Text($0.formatted()).tag($0) }
                    }
                }
                Section {
                    LabeledContent("Prep") { TextField("0:10", text: $recipe.prep).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation) }
                    LabeledContent("Cooking") { TextField("0:20", text: $recipe.cook).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation) }
                    LabeledContent("Total") { TextField("0:30", text: $recipe.total).multilineTextAlignment(.trailing).keyboardType(.numbersAndPunctuation) }
                } header: { Text("Times") } footer: { Text("Hours and minutes, like the card: 1:15 is an hour and a quarter.") }
                Section {
                    TextField("One per line", text: $ingredients, axis: .vertical).lineLimit(6...30)
                } header: { Text("Ingredients") } footer: { Text("One per line. A line in capitals ending in a colon, like GLAZE:, is a heading. Ingredients are used for the allergy check.") }
                Section {
                    TextField("Leave a blank line between steps", text: $recipe.instructions, axis: .vertical).lineLimit(6...40)
                } header: { Text("Instructions") }
                Section {
                    TextField("Cooking style, e.g. Asian", text: $recipe.cuisine)
                    TextField("Source", text: $recipe.source)
                    TextField("Chef’s notes", text: $recipe.notes, axis: .vertical).lineLimit(2...10)
                }
            }
            .birchBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        recipe.ingredients = ingredients.components(separatedBy: .newlines)
                        if let onSave { onSave(recipe.normalized()) } else if !store.save(recipe) {
                            store.toast = "Only the person who added a recipe can change it."
                        }
                        dismiss()
                    }
                    .disabled(recipe.name.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("recipe.done")
                }
            }
            .onAppear { ingredients = recipe.ingredients.joined(separator: "\n") }
        }
    }
}

/// Every ingredient on the menu, by dish. Tick what you already have; print or share the rest.
struct ShoppingListView: View {
    @Environment(DinnerStore.self) private var store
    let eventID: String

    var body: some View {
        if let ev = store.event(eventID) {
            let have = Set(ev.have)
            let list = shoppingList(store.state, ev)
            let text = "Shopping list: \(ev.displayTitle), \(DateText.short(ev.date))\n\n\(shoppingText(store.state, ev, have: have))"
            List {
                Section {
                    Text("Tick anything you already have. Printing and sharing include only what’s left to buy.")
                        .font(.footnote).foregroundStyle(Palette.muted)
                }
                ForEach(list) { group in
                    Section(group.dish.name) {
                        if group.lines.isEmpty {
                            Text("No ingredients listed for this dish.").foregroundStyle(Palette.muted)
                        }
                        ForEach(group.lines) { line in
                            if line.heading {
                                Text(line.text).font(.caption.weight(.bold)).foregroundStyle(Palette.muted)
                            } else {
                                Button { toggle(line.key, in: ev) } label: {
                                    HStack {
                                        Image(systemName: have.contains(line.key) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(have.contains(line.key) ? Palette.pine : Palette.muted)
                                        Text(line.text).strikethrough(have.contains(line.key)).foregroundStyle(have.contains(line.key) ? Palette.muted : Palette.ink)
                                    }
                                }
                                .accessibilityAddTraits(have.contains(line.key) ? .isSelected : [])
                            }
                        }
                    }
                }
            }
            .birchBackground()
            .navigationTitle("Shopping list")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { ShareLink(item: text) { Label("Share", systemImage: "square.and.arrow.up") } }
                ToolbarItem(placement: .secondaryAction) { Button { Printer.print(text: text, title: "Shopping list") } label: { Label("Print", systemImage: "printer") } }
                ToolbarItem(placement: .secondaryAction) {
                    Button { var e = ev; e.have = []; store.save(e) } label: { Label("Clear ticks", systemImage: "arrow.uturn.backward") }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Text("\(plural(remainingToBuy(store.state, ev), "item")) to buy")
                    .font(.subheadline.weight(.semibold)).padding(10).frame(maxWidth: .infinity).background(.bar)
            }
        }
    }

    private func toggle(_ key: String, in ev: DinnerEvent) {
        var e = ev
        if let i = e.have.firstIndex(of: key) { e.have.remove(at: i) } else { e.have.append(key) }
        store.save(e)
    }
}

enum Printer {
    static func print(text: String, title: String) {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.jobName = title
        info.outputType = .general
        controller.printInfo = info
        let formatter = UISimpleTextPrintFormatter(text: text)
        formatter.perPageContentInsets = UIEdgeInsets(top: 54, left: 54, bottom: 54, right: 54)
        controller.printFormatter = formatter
        controller.present(animated: true)
    }
}
