import SwiftUI
import DinnerKit

/// Pick a guest or a recipe by typing: existing names autocomplete (best match first), and a new name can be
/// added on the spot. The same picker serves guest lists, menus, favourites and merging.
struct NamePicker<Item: Identifiable & Named>: View where Item.ID == String {
    let title: String
    let prompt: String
    let items: [Item]
    var excluded: [String] = []
    /// Shown under each name: "last here 3 Mar", "Dessert".
    var detail: (Item) -> String = { _ in "" }
    /// nil when new names aren't allowed (favourites, merging).
    var createLabel: ((String) -> String)?
    let onPick: (Item) -> Void
    var onCreate: ((String) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var focused: Bool

    private var matches: [Item] {
        if query.trimmingCharacters(in: .whitespaces).isEmpty {
            return items.filter { !excluded.contains($0.id) }.sorted { nameLess($0.name, $1.name) }
        }
        return suggest(items, query, limit: 50, excluding: excluded)
    }

    private var canCreate: Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        return createLabel != nil && !q.isEmpty && findByName(items, q) == nil
    }

    var body: some View {
        NavigationStack {
            List {
                if canCreate, let createLabel {
                    Button {
                        onCreate?(query.trimmingCharacters(in: .whitespaces))
                        dismiss()
                    } label: {
                        Label(createLabel(query.trimmingCharacters(in: .whitespaces)), systemImage: "plus.circle.fill")
                            .foregroundStyle(Palette.pine)
                    }
                    .accessibilityIdentifier("picker.create")
                }
                ForEach(matches) { item in
                    Button {
                        onPick(item)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).foregroundStyle(Palette.ink)
                            let d = detail(item)
                            if !d.isEmpty { Text(d).font(.footnote).foregroundStyle(Palette.muted) }
                        }
                    }
                }
                if matches.isEmpty && !canCreate {
                    Text(items.isEmpty ? "Nothing here yet." : "No matches.").foregroundStyle(Palette.muted)
                }
            }
            .birchBackground()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
            .modifier(FocusSearch(focused: $focused))
            .onSubmit(of: .search) {
                if let first = matches.first, norm(first.name) == norm(query) || !canCreate {
                    onPick(first)
                    dismiss()
                } else if canCreate {
                    onCreate?(query.trimmingCharacters(in: .whitespaces))
                    dismiss()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .onAppear { focused = true }
        }
    }
}

/// Puts the cursor straight in the search field (iOS 18 and later).
private struct FocusSearch: ViewModifier {
    var focused: FocusState<Bool>.Binding
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.searchFocused(focused)
        } else {
            content
        }
    }
}
