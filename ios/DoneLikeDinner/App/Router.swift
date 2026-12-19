import SwiftUI
import Observation

enum Tab: String, Hashable, CaseIterable {
    case home, dinners, guests, recipes, settings
}

enum Route: Hashable {
    case event(String)
    case guest(String)
    case recipe(String)
    case plan(String)
    case shopping(String)
    case addRecipes
    case help(String?)
}

/// Which tab is showing and what's pushed on each, so links from the widget, Siri and other screens land in the right place.
@MainActor
@Observable
final class Router {
    /// One router for the app, so Siri and Shortcuts can open a screen.
    static let shared = Router()

    var tab: Tab = .home
    var paths: [Tab: [Route]] = Dictionary(uniqueKeysWithValues: Tab.allCases.map { ($0, []) })
    /// Set when a link asks for a brand-new dinner.
    var wantsNewEvent = false

    func path(_ tab: Tab) -> Binding<[Route]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }

    /// Dinners open on any tab, which must not be tidied away while someone is filling them in.
    var openEventIDs: Set<String> {
        Set(paths.values.flatMap { $0 }.compactMap { if case .event(let id) = $0 { return id } else { return nil } })
    }

    func push(_ route: Route, on tab: Tab? = nil) {
        let t = tab ?? self.tab
        self.tab = t
        paths[t, default: []].append(route)
    }

    func open(_ link: DeepLink) {
        switch link {
        case .event(let id): paths[.dinners] = [Route.event(id)]; tab = .dinners
        case .newEvent: tab = .dinners; wantsNewEvent = true
        case .guest(let id): paths[.guests] = [Route.guest(id)]; tab = .guests
        case .recipe(let id): paths[.recipes] = [Route.recipe(id)]; tab = .recipes
        }
    }
}

/// Destinations shared by every tab's navigation stack.
struct RouteDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content.navigationDestination(for: Route.self) { route in
            switch route {
            case .event(let id): EventEditorView(eventID: id)
            case .guest(let id): GuestDetailView(guestID: id)
            case .recipe(let id): RecipeDetailView(recipeID: id)
            case .plan(let id): PlanDishesView(eventID: id)
            case .shopping(let id): ShoppingListView(eventID: id)
            case .addRecipes: AddRecipesView()
            case .help(let topic): HelpView(initialTopic: topic)
            }
        }
    }
}

extension View {
    func routeDestinations() -> some View { modifier(RouteDestinations()) }
}
