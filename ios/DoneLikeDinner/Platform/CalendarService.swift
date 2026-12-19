import SwiftUI
import EventKit
import EventKitUI
import DinnerKit

/// Puts dinners in the calendar, with the guest list, menu and allergies in the notes.
///
/// One dinner: the system's own "New Event" sheet, pre-filled. It needs no permission; the person checks it and taps Add.
/// All upcoming dinners: asks once for permission to add events (write-only: the app never reads the calendar).
@MainActor
final class CalendarService {
    private let eventStore = EKEventStore()
    private static let addedKey = "calendarAddedEventIDs"

    func makeEvent(_ dinner: DinnerEvent, state: DinnerState) -> EKEvent {
        let ek = EKEvent(eventStore: eventStore)
        ek.title = eventSummary(dinner)
        ek.notes = eventDescription(state, dinner)
        let day = DateText.date(dinner.date) ?? Date()
        let parts = dinner.time.split(separator: ":").compactMap { Int($0) }
        if parts.count == 2, let start = Calendar.current.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day) {
            ek.startDate = start
            ek.endDate = start.addingTimeInterval(3 * 3600)
        } else {
            ek.isAllDay = true
            ek.startDate = day
            ek.endDate = day
        }
        ek.url = DeepLink.event(dinner.id).url
        return ek
    }

    var store: EKEventStore { eventStore }

    /// Adds every upcoming dinner not already added from this device. Returns a message to show.
    func addAll(_ dinners: [DinnerEvent], state: DinnerState) async -> String {
        do {
            guard try await eventStore.requestWriteOnlyAccessToEvents() else {
                return "Calendar access is off. Turn it on in Settings › Done Like Dinner › Calendars."
            }
        } catch {
            return "Couldn’t reach your calendar: \(error.localizedDescription)"
        }
        var added = Set(UserDefaults.standard.stringArray(forKey: Self.addedKey) ?? [])
        var count = 0
        for dinner in dinners where !added.contains(dinner.id) {
            let ek = makeEvent(dinner, state: state)
            ek.calendar = eventStore.defaultCalendarForNewEvents
            do {
                try eventStore.save(ek, span: .thisEvent)
                added.insert(dinner.id)
                count += 1
            } catch {
                return "Couldn’t add “\(ek.title ?? "dinner")”: \(error.localizedDescription)"
            }
        }
        UserDefaults.standard.set(Array(added), forKey: Self.addedKey)
        if count == 0 { return "Your upcoming dinners are already in your calendar." }
        return "Added \(plural(count, "dinner")) to your calendar"
    }
}

/// The system "New Event" sheet, filled in with the dinner.
struct CalendarEventSheet: UIViewControllerRepresentable {
    let event: DinnerEvent
    let state: DinnerState
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: { dismiss() }) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let service = CalendarService()
        let vc = EKEventEditViewController()
        vc.eventStore = service.store
        vc.event = service.makeEvent(event, state: state)
        vc.editViewDelegate = context.coordinator
        context.coordinator.service = service
        return vc
    }

    func updateUIViewController(_ vc: EKEventEditViewController, context: Context) {}

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let dismiss: () -> Void
        var service: CalendarService?
        init(dismiss: @escaping () -> Void) { self.dismiss = dismiss }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) { dismiss() }
    }
}
