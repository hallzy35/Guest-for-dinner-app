import SwiftUI
import UniformTypeIdentifiers
import DinnerKit

/// Every way to get recipes in: one at a time, scanned from a page, a list of titles, or a recipe file.
struct AddRecipesView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(Router.self) private var router
    @State private var newName = ""
    @State private var editing: Recipe?
    @State private var showingFile = false
    @State private var fileItems: [RecipeImportItem]?
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("Recipe name", text: $newName).submitLabel(.done).onSubmit(addOne)
                        .accessibilityIdentifier("addRecipe.name")
                    Button("Add", action: addOne).disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: { Text("One recipe") } footer: {
                Text("Adds it to the family’s recipes and opens the card for you to fill in.")
            }

            Section("More ways") {
                NavigationLink { ScanRecipeView() } label: {
                    OptionRow(symbol: "doc.viewfinder", title: "Scan a page", detail: "Photograph a cookbook page or recipe card")
                }
                NavigationLink { AddManyView() } label: {
                    OptionRow(symbol: "list.bullet.rectangle", title: "Many at once", detail: "Paste or scan a list of titles")
                }
                Button { showingFile = true } label: {
                    OptionRow(symbol: "doc.text", title: "Recipe file", detail: "Load a .json recipe file")
                }
                .tint(.primary)
            }

            if let error {
                Section { Text(error).foregroundStyle(Palette.allergyInk) }
            }

            Section {
                Label("Recipes are shared with everyone in the family who uses the app. You can change the ones you add.", systemImage: "person.3")
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
            .listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .birchBackground()
        .navigationTitle("Add recipes")
        .toolbar { NavigationLink(value: Route.help("add-recipes")) { Image(systemName: "questionmark.circle") }.accessibilityLabel("Help") }
        .fileImporter(isPresented: $showingFile, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                fileItems = try planRecipeImport(store.state, Data(contentsOf: url))
                error = nil
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? "That file couldn’t be read as recipes."
            }
        }
        .sheet(item: Binding(get: { fileItems.map(FilePlan.init) }, set: { if $0 == nil { fileItems = nil } })) { plan in
            RecipeFileReview(items: plan.items)
        }
    }

    private func addOne() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let existed = findByName(store.liveRecipes, name) != nil
        let r = store.createRecipe(named: name)
        newName = ""
        store.toast = existed ? "\(r.name) is already in the recipes" : "Added \(r.name)"
        router.push(.recipe(r.id))
    }

    private struct FilePlan: Identifiable {
        let items: [RecipeImportItem]
        var id: Int { items.count }
    }
}

private struct OptionRow: View {
    let symbol: String, title: String, detail: String
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Palette.pine).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.footnote).foregroundStyle(Palette.muted)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Paste a contents page (or use Live Text in the keyboard to scan one), check the list, add them.
struct AddManyView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var course = ""
    @State private var reviewed: [ParsedDish]?

    var body: some View {
        Form {
            if let reviewed {
                Section {
                    ForEach(reviewed.indices, id: \.self) { i in
                        let dish = reviewed[i]
                        let have = findByName(store.liveRecipes, dish.name) != nil
                        HStack {
                            VStack(alignment: .leading) {
                                Text(dish.name).strikethrough(have)
                                if !dish.course.isEmpty { Text(dish.course).font(.caption).foregroundStyle(Palette.muted) }
                            }
                            Spacer()
                            if have { Text("Already in").font(.caption).foregroundStyle(Palette.muted) }
                        }
                    }
                    .onDelete { self.reviewed?.remove(atOffsets: $0) }
                } header: {
                    Text(plural(reviewed.count, "title"))
                } footer: {
                    Text("Swipe to remove any that aren’t recipes. Ones already in the book are skipped.")
                }
                Section {
                    Button("Add them") {
                        let n = store.addRecipes(reviewed)
                        store.toast = n == 0 ? "Nothing new to add" : "Added \(plural(n, "recipe"))"
                        dismiss()
                    }
                    .disabled(reviewed.isEmpty)
                    Button("Back to the text") { self.reviewed = nil }
                }
            } else {
                Section {
                    TextEditor(text: $text).frame(minHeight: 220).font(.body)
                        .overlay(alignment: .topLeading) {
                            if text.isEmpty {
                                Text("One title per line. Headings like “Desserts” set the course for the lines below.")
                                    .foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 4).allowsHitTesting(false)
                            }
                        }
                } footer: {
                    Text("To scan a contents page, tap in the box, then tap Scan Text in the keyboard bar (or touch and hold and choose Scan Text).")
                }
                Section {
                    Picker("Course if no heading", selection: $course) {
                        Text("None").tag("")
                        ForEach(courses, id: \.self) { Text($0).tag($0) }
                    }
                    Button("Review list") { reviewed = parseDishList(text, defaultCourse: course) }
                        .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .birchBackground()
        .navigationTitle("Many at once")
    }
}

/// The recipes in a file, shown before anything changes.
struct RecipeFileReview: View {
    @Environment(DinnerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let items: [RecipeImportItem]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(items) { item in
                        HStack {
                            Text(item.recipe.name)
                            Spacer()
                            if let existing = item.existing {
                                Text(store.canEdit(existing) ? "Updates existing" : "Someone else’s · skipped")
                                    .font(.caption).foregroundStyle(Palette.muted)
                            } else {
                                Text("New").font(.caption.weight(.semibold)).foregroundStyle(Palette.pine)
                            }
                        }
                    }
                } header: { Text(plural(items.count, "recipe")) }
            }
            .navigationTitle("Recipe file")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Load") {
                        let r = store.loadRecipeFile(items)
                        var parts = ["Added \(r.added)", "updated \(r.updated)"]
                        if r.skipped > 0 { parts.append("skipped \(r.skipped)") }
                        store.toast = parts.joined(separator: ", ")
                        dismiss()
                    }
                }
            }
        }
    }
}
