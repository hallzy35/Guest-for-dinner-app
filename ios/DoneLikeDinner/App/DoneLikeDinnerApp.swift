import SwiftUI
import CloudKit
import UIKit
import DinnerKit

@main
struct DoneLikeDinnerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: DinnerStore
    @State private var router = Router.shared
    @State private var cloud: CloudCoordinator?
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let store = DinnerStore()
        _store = State(initialValue: store)
        Appearance.apply()
        if AppConfig.cloudKitEnabled { _cloud = State(initialValue: CloudCoordinator(store: store)) }
        // Screenshots and UI tests open a screen directly: -link donelikedinner://event/<id>
        let args = ProcessInfo.processInfo.arguments
        if AppConfig.isDemo, let i = args.firstIndex(of: "-link"), i + 1 < args.count,
           let url = URL(string: args[i + 1]), let link = DeepLink(url: url) {
            Router.shared.open(link)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(router)
                .tint(Palette.pine)
                .preferredColorScheme(AppConfig.isDemo && ProcessInfo.processInfo.arguments.contains("-dark") ? .dark : nil)
                .onOpenURL { url in
                    if let link = DeepLink(url: url) { router.open(link) }
                }
                .task { await cloud?.start() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await cloud?.refresh() } }
            if phase == .background { store.writeWidgetSnapshot() }
        }
    }
}

/// Registers for the silent pushes CloudKit sends when another device changes something.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if AppConfig.cloudKitEnabled { application.registerForRemoteNotifications() }
        return true
    }
}

/// Owns the two sync engines and keeps the account status current.
@MainActor
final class CloudCoordinator {
    private let container: CKContainer
    private let store: DinnerStore
    private var privateSync: PrivateSync?
    private let recipeSync: RecipeSync
    private var observer: NSObjectProtocol?

    init(store: DinnerStore) {
        self.store = store
        container = CKContainer(identifier: AppConfig.cloudKitContainer)
        recipeSync = RecipeSync(container: container, store: store)
        store.recipeSync = recipeSync
        observer = NotificationCenter.default.addObserver(forName: .CKAccountChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.checkAccount() }
        }
    }

    func start() async {
        await checkAccount()
        await store.updateMyCredits() // fetches the family's recipes first
        await recipeSync.push()
    }

    func refresh() async {
        await store.updateMyCredits()
        await recipeSync.push()
        await privateSync?.syncNow()
    }

    private func checkAccount() async {
        let status = (try? await container.accountStatus()) ?? .couldNotDetermine
        switch status {
        case .available:
            store.sync.account = .available
            await recipeSync.identifyUser()
            if privateSync == nil {
                let sync = PrivateSync(container: container, store: store)
                privateSync = sync
                store.privateSync = sync
            }
        case .noAccount: store.sync.account = .noAccount
        case .restricted: store.sync.account = .restricted
        case .temporarilyUnavailable: store.sync.account = .temporarilyUnavailable
        default: store.sync.account = .unknown
        }
    }
}

/// Serif large titles and the birch background in navigation bars, to match the brand.
enum Appearance {
    static func apply() {
        let serif = { (style: UIFont.TextStyle, weight: UIFont.Weight) -> UIFont in
            let base = UIFont.preferredFont(forTextStyle: style)
            let descriptor = base.fontDescriptor.withDesign(.serif)?.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]]) ?? base.fontDescriptor
            return UIFont(descriptor: descriptor, size: 0)
        }
        let nav = UINavigationBarAppearance()
        nav.configureWithTransparentBackground()
        nav.largeTitleTextAttributes = [.font: serif(.largeTitle, .bold), .foregroundColor: UIColor(Palette.ink)]
        nav.titleTextAttributes = [.font: serif(.headline, .semibold), .foregroundColor: UIColor(Palette.ink)]
        let scrolled = UINavigationBarAppearance()
        scrolled.configureWithDefaultBackground()
        scrolled.largeTitleTextAttributes = nav.largeTitleTextAttributes
        scrolled.titleTextAttributes = nav.titleTextAttributes
        UINavigationBar.appearance().standardAppearance = scrolled
        UINavigationBar.appearance().scrollEdgeAppearance = nav
        UINavigationBar.appearance().compactAppearance = scrolled
    }
}
