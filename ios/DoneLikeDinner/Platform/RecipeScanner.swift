import SwiftUI
import PhotosUI
import Vision
import VisionKit
import DinnerKit

/// Reads text from photographed pages on the device with Vision. Nothing leaves the phone.
enum TextRecognizer {
    static func boxes(in image: CGImage) async throws -> [TextBox] {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error { continuation.resume(throwing: error); return }
                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                let boxes = observations.compactMap { o -> TextBox? in
                    guard let text = o.topCandidates(1).first?.string else { return nil }
                    let b = o.boundingBox // origin bottom-left; flip to top-left
                    return TextBox(text: text, minX: b.minX, minY: 1 - b.maxY, maxX: b.maxX, maxY: 1 - b.minY)
                }
                continuation.resume(returning: boxes)
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            do {
                try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    /// Lines from several pages, each page in reading order.
    static func lines(in images: [UIImage]) async throws -> [String] {
        var out: [String] = []
        for image in images {
            guard let cg = image.cgImage else { continue }
            out += readingOrder(try await boxes(in: cg))
        }
        return out
    }
}

/// The system document camera: finds the page edges, flattens and crops.
struct DocumentCamera: UIViewControllerRepresentable {
    let onScan: ([UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentCamera
        init(_ parent: DocumentCamera) { self.parent = parent }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            parent.onScan((0..<scan.pageCount).map(scan.imageOfPage))
            parent.dismiss()
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.dismiss() }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { parent.dismiss() }
    }
}

/// Scan a cookbook page (or pick a photo of one) and turn it into a recipe to check before saving.
struct ScanRecipeView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(Router.self) private var router
    @State private var showingCamera = false
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var draft: RecipeDraft?
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Image(systemName: "doc.viewfinder").font(.system(size: 34, weight: .light)).foregroundStyle(Palette.ochre)
                    Text("Scan a recipe page").font(.display(.title3))
                    Text("Point the camera at a cookbook or a handwritten card. The text is read on this device, then you check the title, ingredients, steps and times before it’s saved.")
                        .font(.subheadline).foregroundStyle(Palette.muted)
                }
                .padding(.vertical, 6)
                if VNDocumentCameraViewController.isSupported {
                    Button { showingCamera = true } label: { Label("Scan with camera", systemImage: "camera") }
                }
                PhotosPicker(selection: $photo, matching: .images) { Label("Choose a photo", systemImage: "photo") }
            } footer: {
                Text("Two-page spreads work best one page at a time. Printed text reads more reliably than handwriting.")
            }
            if reading {
                Section { HStack { ProgressView(); Text("Reading the page…").padding(.leading, 8) } }
            }
            if let error {
                Section { Text(error).foregroundStyle(Palette.allergyInk) }
            }
        }
        .birchBackground()
        .navigationTitle("Scan a recipe")
        .fullScreenCover(isPresented: $showingCamera) {
            DocumentCamera { images in Task { await read(images) } }.ignoresSafeArea()
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await read([image])
                } else {
                    error = "Couldn’t open that photo."
                }
                photo = nil
            }
        }
        .sheet(item: Binding(get: { draft.map { IdentifiedDraft(draft: $0) } }, set: { if $0 == nil { draft = nil } })) { item in
            RecipeEditorView(recipe: item.draft.recipe, title: "Check the recipe") { recipe in
                let saved = store.createRecipeFromScan(recipe)
                store.toast = "Added \(saved.name) to the family recipes"
                router.push(.recipe(saved.id))
            }
        }
    }

    private func read(_ images: [UIImage]) async {
        reading = true
        error = nil
        defer { reading = false }
        do {
            let lines = try await TextRecognizer.lines(in: images)
            guard !lines.isEmpty else { error = "No text found. Try again in brighter light, with the page flat."; return }
            var parsed = parseRecipeText(lines)
            if parsed.recipe.name.isEmpty { parsed.recipe.name = "Scanned recipe" }
            if !parsed.leftovers.isEmpty {
                parsed.recipe.notes = ([parsed.recipe.notes] + parsed.leftovers).filter { !$0.isEmpty }.joined(separator: "\n")
            }
            draft = parsed
        } catch {
            self.error = "Couldn’t read the page: \(error.localizedDescription)"
        }
    }

    private struct IdentifiedDraft: Identifiable {
        let draft: RecipeDraft
        var id: String { draft.recipe.id }
    }
}

extension DinnerStore {
    /// Saves a scanned recipe as new, even if one with the same name exists (the cook has just checked it).
    func createRecipeFromScan(_ recipe: Recipe) -> Recipe {
        var r = recipe
        r.id = newId()
        r.authorID = nil
        save(r)
        return state.recipe(r.id) ?? r
    }
}
