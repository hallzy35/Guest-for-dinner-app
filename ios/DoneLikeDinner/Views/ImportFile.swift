import SwiftUI
import UniformTypeIdentifiers
import DinnerKit

extension View {
    /// Picks a recipe or backup file, shows what's in it, and imports it once confirmed. Both import screens use this,
    /// so they take the same files.
    func importsFile(isPresented: Binding<Bool>) -> some View { modifier(FileImport(picking: isPresented)) }
}

private struct FileImport: ViewModifier {
    @Environment(DinnerStore.self) private var store
    @Binding var picking: Bool
    @State private var preview: ImportPreview?
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: demoFile == nil ? $picking : .constant(false), allowedContentTypes: [.json]) { result in
                load {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    return try Data(contentsOf: url)
                }
            }
            .onChange(of: picking) { _, now in
                guard now, let demoFile else { return }
                picking = false
                load { Data(demoFile.utf8) }
            }
            .sheet(item: $preview) { ImportPreviewSheet(preview: $0) }
            .alert("Can’t import this file", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(problem ?? "") }
    }

    /// The UI tests can't work the system file picker, so with sample data they hand over the file's text instead.
    private var demoFile: String? {
        AppConfig.isDemo ? ProcessInfo.processInfo.environment["DEMO_IMPORT_FILE"] : nil
    }

    private func load(_ read: () throws -> Data) {
        do {
            let data = try read()
            preview = ImportPreview(data: data, plan: try store.previewImport(data))
        } catch {
            problem = (error as? BackupError)?.errorDescription ?? "That file couldn’t be read. Nothing was imported."
        }
    }
}

private struct ImportPreview: Identifiable {
    let id = UUID()
    let data: Data
    let plan: ImportPlan
}

/// What's in a file and what importing it would do, shown before anything changes.
private struct ImportPreviewSheet: View {
    @Environment(DinnerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let preview: ImportPreview
    private var plan: ImportPlan { preview.plan }

    var body: some View {
        NavigationStack {
            List {
                if !plan.hasChanges {
                    Text(nothingToDo).accessibilityIdentifier("import.nothing")
                }
                Section {
                    row("Recipes", plan.recipeCounts)
                    row("Guests", plan.guests)
                    row("Dinners", plan.events)
                } footer: { Text(notes) }

                recipes("New", plan.recipes.filter { $0.outcome == .added })
                recipes("Updated", plan.recipes.filter { item in
                    if case .credited = item.outcome { return true }
                    return item.outcome == .updated || item.outcome == .removed
                })
                recipes("Skipped", plan.recipes.filter(\.outcome.isSkipped))
                recipes("Already here", plan.recipes.filter { $0.outcome == .alreadyHere })
            }
            .navigationTitle("Import file")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import", action: importNow).disabled(!plan.hasChanges).accessibilityIdentifier("import.confirm")
                }
            }
        }
    }

    private func importNow() {
        do {
            let done = try store.importFile(preview.data)
            let recipes = text(done.recipeCounts)
            store.toast = recipes.isEmpty ? "File imported" : "Recipes: \(recipes)"
        } catch {
            store.toast = "That file couldn’t be imported."
        }
        dismiss()
    }

    private var nothingToDo: String {
        plan.recipeCounts.skipped + plan.guests.skipped + plan.events.skipped > 0
            ? "Nothing in this file will change what’s here."
            : "Everything in this file is already here. Nothing will change."
    }

    private var notes: String {
        var lines: [String] = []
        if plan.guests.skipped + plan.events.skipped > 0 {
            lines.append("Skipped guests and dinners were edited or deleted here more recently.")
        }
        if plan.creditsNotHere > 0 {
            lines.append("This file also names who added \(plural(plan.creditsNotHere, "recipe")) that \(plan.creditsNotHere == 1 ? "isn’t" : "aren’t") in the app.")
        }
        lines.append("Recipes someone else in the family added are never changed.")
        return lines.joined(separator: " ")
    }

    @ViewBuilder
    private func recipes(_ title: String, _ items: [ImportedRecipe]) -> some View {
        if !items.isEmpty {
            Section("\(title) (\(items.count))") {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name.isEmpty ? "No name" : item.name)
                        if let why = reason(item.outcome) { Text(why).font(.caption).foregroundStyle(Palette.muted) }
                    }
                }
            }
        }
    }

    private func reason(_ outcome: ImportOutcome) -> String? {
        switch outcome {
        case .added, .updated, .alreadyHere: return nil
        case .credited(let name): return "Added by \(name)"
        case .removed: return "Removed from the recipes"
        case .newerHere: return "The one here was edited more recently"
        case .someoneElses: return "Someone else’s, so only they can change it"
        case .removedEarlier: return "It was removed from the recipes"
        }
    }

    private func row(_ title: String, _ c: MergeCounts) -> some View {
        LabeledContent(title) { Text(text(c).isEmpty ? "No change" : text(c)) }
    }

    private func text(_ c: MergeCounts) -> String {
        [(c.added, "new"), (c.updated, "updated"), (c.removed, "removed"), (c.skipped, "skipped")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }.joined(separator: " · ")
    }
}
