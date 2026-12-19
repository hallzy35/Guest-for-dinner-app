import SwiftUI
import DinnerKit

struct EventsListView: View {
    @Environment(DinnerStore.self) private var store
    @Environment(Router.self) private var router
    @State private var query = ""
    @State private var calendar = CalendarService()

    var body: some View {
        let today = store.today
        let q = norm(query)
        let matching = store.state.events.filter { e in
            q.isEmpty || norm(([e.date, e.title] + e.guestIds.map(store.guestName) + e.dishes.map { store.recipeName($0.dishId) }).joined(separator: " ")).contains(q)
        }
        let upcoming = sortEventsAsc(matching.filter { $0.date >= today })
        let past = sortEventsDesc(matching.filter { $0.date < today })

        List {
            if store.state.events.isEmpty {
                EmptyStateView(symbol: "calendar.badge.plus", title: "No dinners yet",
                               message: "Plan your next dinner, or record one you’ve already hosted from your notes.",
                               actionTitle: "Plan a dinner", action: newDinner)
                    .listRowBackground(Color.clear)
            }
            if !upcoming.isEmpty {
                Section("Upcoming") {
                    ForEach(upcoming) { e in row(e) }
                }
            }
            if !past.isEmpty {
                Section("Past") {
                    ForEach(past) { e in row(e) }
                }
            }
        }
        .listStyle(.plain)
        .birchBackground()
        .navigationTitle("Dinners")
        .searchable(text: $query, prompt: "Date, occasion, guest or dish")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: newDinner) { Label("Plan a dinner", systemImage: "plus") }
                    .accessibilityIdentifier("dinners.plan")
            }
            if !upcomingEvents(store.state, today: today).isEmpty {
                ToolbarItem(placement: .secondaryAction) {
                    Button {
                        Task { await addAllToCalendar() }
                    } label: { Label("Add upcoming to Calendar", systemImage: "calendar.badge.plus") }
                }
            }
        }
        .onAppear { store.pruneEmptyEvents(except: router.openEventIDs) }
        .onChange(of: router.wantsNewEvent, initial: true) { _, wants in
            if wants {
                router.wantsNewEvent = false
                newDinner()
            }
        }
    }

    private func row(_ e: DinnerEvent) -> some View {
        NavigationLink(value: Route.event(e.id)) { EventCard(event: e) }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
            .swipeActions {
                Button(role: .destructive) { store.delete(event: e.id) } label: { Label("Delete", systemImage: "trash") }
            }
    }

    private func newDinner() {
        let e = DinnerEvent(date: store.today)
        store.save(e)
        router.push(.event(e.id), on: .dinners)
    }

    private func addAllToCalendar() async {
        let upcoming = upcomingEvents(store.state, today: store.today)
        let result = await calendar.addAll(upcoming, state: store.state)
        store.toast = result
    }
}
