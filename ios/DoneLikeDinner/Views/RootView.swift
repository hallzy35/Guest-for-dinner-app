import SwiftUI
import DinnerKit

struct RootView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var store = store
        @Bindable var router = router
        Group {
            if store.profile.hasOnboarded {
                tabs
            } else {
                OnboardingView()
            }
        }
        .modifier(ToastOverlay(message: $store.toast))
    }

    private var tabs: some View {
        @Bindable var router = router
        return TabView(selection: $router.tab) {
            NavigationStack(path: router.path(.home)) { HomeView().routeDestinations() }
                .tabItem { Label("Home", systemImage: "house") }
                .tag(Tab.home)
            NavigationStack(path: router.path(.dinners)) { EventsListView().routeDestinations() }
                .tabItem { Label("Dinners", systemImage: "fork.knife") }
                .tag(Tab.dinners)
            NavigationStack(path: router.path(.guests)) { GuestsListView().routeDestinations() }
                .tabItem { Label("Guests", systemImage: "person.2") }
                .tag(Tab.guests)
            NavigationStack(path: router.path(.recipes)) { RecipesView().routeDestinations() }
                .tabItem { Label("Recipes", systemImage: "book.closed") }
                .tag(Tab.recipes)
            NavigationStack(path: router.path(.settings)) { SettingsView().routeDestinations() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(Tab.settings)
        }
        .modifier(SidebarAdaptable())
    }
}

/// On iPadOS 18 and later the tabs can become a sidebar.
private struct SidebarAdaptable: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.tabViewStyle(.sidebarAdaptable)
        } else {
            content
        }
    }
}
