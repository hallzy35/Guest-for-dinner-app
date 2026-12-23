import SwiftUI
import UniformTypeIdentifiers
import DinnerKit

struct SettingsView: View {
    @Environment(DinnerStore.self) private var store
    @State private var importing = false
    @State private var exporting = false
    @State private var exportDoc: BackupDocument?
    @State private var preview: ImportPreview?
    @State private var message: String?

    var body: some View {
        @Bindable var store = store
        Form {
            Section {
                TextField("First name", text: $store.profile.authorName)
                    .textContentType(.givenName)
                    .onSubmit { Task { await store.updateMyCredits() } }
                    .onChange(of: store.profile.authorName) { _, _ in store.profile.save() }
            } header: { Text("Your name") } footer: {
                Text("Shown on the recipes you add, so the family knows whose they are.")
            }

            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.sync.account == .available ? "iCloud" : "iCloud sync")
                        Text(store.sync.summary).font(.footnote).foregroundStyle(Palette.muted)
                    }
                } icon: {
                    Image(systemName: store.sync.account == .available ? "checkmark.icloud" : "icloud.slash")
                        .foregroundStyle(store.sync.account == .available ? Palette.pine : Palette.muted)
                }
                if store.sync.account == .available {
                    Button("Sync now") {
                        Task {
                            await store.privateSync?.syncNow()
                            await store.recipeSync?.refresh()
                        }
                    }
                }
                LabeledContent("Guests", value: "\(store.state.guests.count)")
                LabeledContent("Dinners", value: "\(store.state.events.count)")
                LabeledContent("Family recipes", value: "\(store.liveRecipes.count)")
            } header: { Text("Your data") } footer: {
                Text("Your guests and dinners are private to your Apple Account. Recipes are shared with everyone in the family who uses the app.")
            }

            Section {
                Button { save() } label: { Label("Save a backup", systemImage: "square.and.arrow.down") }
                Button { importing = true } label: { Label("Import a backup", systemImage: "square.and.arrow.up") }
                    .accessibilityIdentifier("settings.import")
            } header: { Text("Backups") } footer: {
                if let last = store.profile.lastBackup {
                    Text("Last backup \(last.formatted(.relative(presentation: .named))). Backups work with the web version too.")
                } else {
                    Text("Import a backup file from the web version to bring your guests, dinners and recipes across. You’ll see what will change first.")
                }
            }

            Section {
                NavigationLink(value: Route.help(nil)) { Label("Help", systemImage: "questionmark.circle") }
                NavigationLink(value: Route.addRecipes) { Label("Add recipes", systemImage: "plus.rectangle.on.rectangle") }
                Link(destination: URL(string: "https://hallzy35.github.io/Guest-for-dinner-app/privacy.html")!) {
                    Label("Privacy", systemImage: "hand.raised")
                }
            }

            Section {
                VStack(spacing: 6) {
                    BrandMark(size: 56)
                    Text("Done Like Dinner").font(.display(.headline))
                    Text("Version \(Bundle.main.shortVersion)").font(.caption).foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
        }
        .scrollContentBackground(.hidden)
        .birchBackground()
        .navigationTitle("Settings")
        .onDisappear { Task { await store.updateMyCredits() } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let (state, summary) = try store.previewImport(Data(contentsOf: url))
                preview = ImportPreview(state: state, summary: summary)
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? "That file couldn’t be read."
            }
        }
        .fileExporter(isPresented: $exporting, document: exportDoc, contentType: .json, defaultFilename: "done-like-dinner-backup-\(isoDay())") { result in
            if case .success = result { store.toast = "Backup saved" }
        }
        .sheet(item: $preview) { p in ImportPreviewSheet(preview: p) }
        .alert("Backup", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private func save() {
        do {
            exportDoc = BackupDocument(data: try store.exportBackup())
            exporting = true
        } catch {
            message = "Couldn’t make the backup: \(error.localizedDescription)"
        }
    }
}

struct ImportPreview: Identifiable {
    let id = UUID()
    let state: DinnerState
    let summary: MergeSummary
}

private struct ImportPreviewSheet: View {
    @Environment(DinnerStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let preview: ImportPreview

    var body: some View {
        NavigationStack {
            List {
                if preview.summary.hasChanges {
                    Section {
                        row("Guests", preview.summary.guests)
                        row("Dinners", preview.summary.events)
                        row("Recipes", preview.summary.recipes)
                    } footer: {
                        Text("Where the same thing was changed in both places, the most recent edit is kept. Recipes someone else in the family added are never overwritten.")
                    }
                } else {
                    Text("Everything in this file is already here. Nothing will change.")
                }
            }
            .navigationTitle("Import backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import") {
                        store.applyImport(preview.state)
                        store.toast = "Backup imported"
                        dismiss()
                    }
                    .disabled(!preview.summary.hasChanges)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ title: String, _ c: MergeCounts) -> some View {
        LabeledContent(title) {
            Text([c.added > 0 ? "\(c.added) new" : nil, c.updated > 0 ? "\(c.updated) updated" : nil, c.removed > 0 ? "\(c.removed) removed" : nil]
                .compactMap { $0 }.joined(separator: " · ").ifEmpty("No change"))
        }
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

extension Bundle {
    var shortVersion: String {
        let v = infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = infoDictionary?["CFBundleVersion"] as? String ?? ""
        return b.isEmpty ? v : "\(v) (\(b))"
    }
}

/// The monogram from the app icon, drawn in SwiftUI so it's sharp at any size.
struct BrandMark: View {
    var size: CGFloat = 64
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.225, style: .continuous).fill(Palette.forest)
            Circle().strokeBorder(Palette.birch.opacity(0.9), lineWidth: size * 0.025).padding(size * 0.14)
            Circle().strokeBorder(Palette.birch.opacity(0.5), lineWidth: size * 0.012).padding(size * 0.19)
            Text("D").font(.system(size: size * 0.46, weight: .semibold, design: .serif)).italic().foregroundStyle(Palette.birch)
                .offset(y: -size * 0.02)
            Rectangle().fill(Palette.campfire).frame(width: size * 0.22, height: size * 0.022).offset(y: size * 0.2)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
