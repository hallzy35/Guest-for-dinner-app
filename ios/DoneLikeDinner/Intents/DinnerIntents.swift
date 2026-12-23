import AppIntents
import Foundation
import DinnerKit

/// Which day Siri is asked about.
enum DayOption: String, AppEnum {
    case next, today, tomorrow, monday, tuesday, wednesday, thursday, friday, saturday, sunday

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Day"
    static var caseDisplayRepresentations: [DayOption: DisplayRepresentation] = [
        .next: "Next dinner", .today: "Tonight", .tomorrow: "Tomorrow",
        .monday: "Monday", .tuesday: "Tuesday", .wednesday: "Wednesday", .thursday: "Thursday",
        .friday: "Friday", .saturday: "Saturday", .sunday: "Sunday",
    ]

    var choice: DayChoice {
        switch self {
        case .next: return .next
        case .today: return .today
        case .tomorrow: return .tomorrow
        case .sunday: return .weekday(1)
        case .monday: return .weekday(2)
        case .tuesday: return .weekday(3)
        case .wednesday: return .weekday(4)
        case .thursday: return .weekday(5)
        case .friday: return .weekday(6)
        case .saturday: return .weekday(7)
        }
    }

    /// How the day reads in an answer: "Nothing's planned for Saturday yet."
    var spoken: String {
        switch self {
        case .next: return "the next few weeks"
        case .today: return "tonight"
        case .tomorrow: return "tomorrow"
        default: return rawValue.capitalized
        }
    }
}

struct WhoIsComingIntent: AppIntent {
    static var title: LocalizedStringResource = "Who’s Coming"
    static var description = IntentDescription("Tells you who’s coming to a dinner, and any allergies to watch.")

    @Parameter(title: "Day", default: .next) var day: DayOption

    static var parameterSummary: some ParameterSummary { Summary("Who’s coming \(\.$day)") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let state = DinnerStore.loadForIntents()
        let ev = dinner(on: day.choice, in: state, today: isoDay())
        return .result(dialog: IntentDialog(stringLiteral: whosComingAnswer(state, ev, dayName: day.spoken)))
    }
}

struct WhatsOnTheMenuIntent: AppIntent {
    static var title: LocalizedStringResource = "What’s on the Menu"
    static var description = IntentDescription("Reads out the menu for a dinner.")

    @Parameter(title: "Day", default: .next) var day: DayOption

    static var parameterSummary: some ParameterSummary { Summary("What’s on the menu \(\.$day)") }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let state = DinnerStore.loadForIntents()
        let ev = dinner(on: day.choice, in: state, today: isoDay())
        return .result(dialog: IntentDialog(stringLiteral: menuAnswer(state, ev, dayName: day.spoken)))
    }
}

struct OpenNextDinnerIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Next Dinner"
    static var description = IntentDescription("Opens the next dinner you’ve planned.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let state = DinnerStore.loadForIntents()
        if let ev = upcomingEvents(state, today: isoDay()).first {
            Router.shared.open(.event(ev.id))
        } else {
            Router.shared.tab = .dinners
        }
        return .result()
    }
}

struct PlanDinnerIntent: AppIntent {
    static var title: LocalizedStringResource = "Plan a Dinner"
    static var description = IntentDescription("Starts planning a new dinner.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Router.shared.open(.newEvent)
        return .result()
    }
}

/// Phrases Siri recognises without any setup. Apple requires the app's name in each one.
struct DinnerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: WhoIsComingIntent(), phrases: [
            "Who’s coming to dinner in \(.applicationName)",
            "Who’s coming \(\.$day) in \(.applicationName)",
            "Ask \(.applicationName) who’s coming",
            "Ask \(.applicationName) who’s coming \(\.$day)",
        ], shortTitle: "Who’s Coming", systemImageName: "person.2")
        AppShortcut(intent: WhatsOnTheMenuIntent(), phrases: [
            "What’s on the menu in \(.applicationName)",
            "What’s on the menu \(\.$day) in \(.applicationName)",
            "Ask \(.applicationName) what’s for dinner",
        ], shortTitle: "What’s on the Menu", systemImageName: "menucard")
        AppShortcut(intent: OpenNextDinnerIntent(), phrases: [
            "Open my next dinner in \(.applicationName)",
            "Show the next dinner in \(.applicationName)",
        ], shortTitle: "Next Dinner", systemImageName: "fork.knife")
        AppShortcut(intent: PlanDinnerIntent(), phrases: [
            "Plan a dinner in \(.applicationName)",
            "Plan a dinner party with \(.applicationName)",
        ], shortTitle: "Plan a Dinner", systemImageName: "calendar.badge.plus")
    }
}
