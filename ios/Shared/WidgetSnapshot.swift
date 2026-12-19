import Foundation

/// The little the widget needs about upcoming dinners. The app writes it to the App Group folder after every
/// change; the widget only reads it, so the widget never has to load (or understand) the whole store.
struct WidgetSnapshot: Codable, Equatable {
    struct Dinner: Codable, Equatable, Identifiable {
        var id: String
        /// "YYYY-MM-DD"
        var date: String
        var time: String
        var title: String
        var guests: [String]
        var menu: [String]
        /// "Ann: shellfish"
        var allergies: [String]
        /// Dishes on the menu that hit a guest's allergy: "Prawn cocktail (Ann)"
        var clashes: [String]
    }

    var dinners: [Dinner]
    var generatedAt: Date

    static let empty = WidgetSnapshot(dinners: [], generatedAt: .distantPast)

    private static var url: URL { AppConfig.sharedFolder.appendingPathComponent("widget-snapshot.json") }

    static func load() -> WidgetSnapshot {
        guard let data = try? Data(contentsOf: url), let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return .empty }
        return snap
    }

    func save() throws {
        try JSONEncoder().encode(self).write(to: Self.url, options: [.atomic])
    }

    /// Dinners from today on, soonest first.
    func upcoming(today: String) -> [Dinner] { dinners.filter { $0.date >= today } }
}
