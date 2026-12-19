import Foundation

// Calendar entries, menu cards and Siri answers: text built from a dinner.

/// Start and end as calendar strings. Timed dinners are "floating" local time and last `hours`.
public struct EventTimes: Equatable, Sendable {
    public let allDay: Bool
    public let start: String
    public let end: String
}

private func dayParts(_ iso: String) -> (Int, Int, Int)? {
    let p = iso.split(separator: "-").compactMap { Int($0) }
    return p.count == 3 ? (p[0], p[1], p[2]) : nil
}

private var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}

/// "YYYY-MM-DD" + n days, without time-zone surprises.
public func addDays(_ iso: String, _ n: Int) -> String {
    guard let (y, m, d) = dayParts(iso), let date = utc.date(from: DateComponents(year: y, month: m, day: d + n)) else { return iso }
    return isoDay(date, calendar: utc)
}

/// 1 = Sunday … 7 = Saturday, as Calendar numbers weekdays.
public func weekday(of iso: String) -> Int? {
    guard let (y, m, d) = dayParts(iso), let date = utc.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
    return utc.component(.weekday, from: date)
}

public func eventTimes(_ ev: DinnerEvent, hours: Int = 3) -> EventTimes {
    let compact = { (s: String) in s.replacingOccurrences(of: "-", with: "") }
    let tp = ev.time.split(separator: ":").compactMap { Int($0) }
    guard tp.count == 2, let (y, m, d) = dayParts(ev.date),
          let start = utc.date(from: DateComponents(year: y, month: m, day: d, hour: tp[0], minute: tp[1])) else {
        return EventTimes(allDay: true, start: compact(ev.date), end: compact(addDays(ev.date, 1)))
    }
    let end = start.addingTimeInterval(TimeInterval(hours * 3600))
    let f = { (dt: Date) -> String in
        let c = utc.dateComponents([.year, .month, .day, .hour, .minute], from: dt)
        return String(format: "%04d%02d%02dT%02d%02d00", c.year!, c.month!, c.day!, c.hour!, c.minute!)
    }
    return EventTimes(allDay: false, start: f(start), end: f(end))
}

public func eventSummary(_ ev: DinnerEvent) -> String { ev.title.isEmpty ? "Dinner" : ev.title }

/// Calendar notes for the host: guests, menu, drinks and allergies.
public func eventDescription(_ state: DinnerState, _ ev: DinnerEvent) -> String {
    var lines: [String] = []
    let guests = ev.guestIds.compactMap { state.guest($0)?.name }
    if !guests.isEmpty { lines.append("Guests: \(guests.joined(separator: ", "))") }
    let dishes = sortedMenu(state, ev).compactMap { state.recipe($0.dishId)?.name }
    if !dishes.isEmpty { lines.append("Menu: \(dishes.joined(separator: ", "))") }
    if !ev.beverages.isEmpty { lines.append("Drinks: \(ev.beverages)") }
    for id in ev.guestIds {
        if let g = state.guest(id), !g.allergies.isEmpty { lines.append("\(g.name) is allergic to \(g.allergies.joined(separator: ", "))") }
    }
    return lines.joined(separator: "\n")
}

public func googleCalendarURL(_ state: DinnerState, _ ev: DinnerEvent) -> URL {
    let t = eventTimes(ev)
    var c = URLComponents(string: "https://calendar.google.com/calendar/render")!
    c.queryItems = [
        URLQueryItem(name: "action", value: "TEMPLATE"),
        URLQueryItem(name: "text", value: eventSummary(ev)),
        URLQueryItem(name: "dates", value: "\(t.start)/\(t.end)"),
        URLQueryItem(name: "details", value: eventDescription(state, ev)),
    ]
    // URLComponents leaves "/" unescaped in queries; encode it like the web app's URLSearchParams.
    c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "/", with: "%2F")
    return c.url!
}

// MARK: - menu card for guests

/// The menu, by course, to send to guests. Deliberately leaves out other guests' allergies, notes and preferences:
/// those are the host's private notes.
public func menuCardText(_ state: DinnerState, _ ev: DinnerEvent, formattedDate: String, hostName: String = "") -> String {
    var lines = ["\(eventSummary(ev)) · \(formattedDate)"]
    if !ev.time.isEmpty, let t = displayTime(ev.time) { lines[0] += " · \(t)" }
    lines.append("")
    var lastCourse: String?
    for entry in sortedMenu(state, ev) {
        guard let dish = state.recipe(entry.dishId) else { continue }
        let course = dish.course.isEmpty ? nil : dish.course
        if course != lastCourse, let course {
            if lastCourse != nil { lines.append("") }
            lines.append(course.uppercased())
        }
        lastCourse = course ?? lastCourse
        lines.append(dish.name)
    }
    if lastCourse == nil && ev.dishes.isEmpty { lines.append("Menu to be announced") }
    lines.append("")
    lines.append(hostName.isEmpty ? "Can’t wait to see you." : "Can’t wait to see you. — \(hostName)")
    return lines.joined(separator: "\n")
}

/// "19:30" → "7:30 PM" in the device's locale.
public func displayTime(_ hhmm: String, locale: Locale = .current) -> String? {
    let p = hhmm.split(separator: ":").compactMap { Int($0) }
    guard p.count == 2, let date = utc.date(from: DateComponents(year: 2000, month: 1, day: 1, hour: p[0], minute: p[1])) else { return nil }
    let f = DateFormatter()
    f.locale = locale
    f.timeZone = TimeZone(identifier: "UTC")
    f.timeStyle = .short
    f.dateStyle = .none
    return f.string(from: date)
}

// MARK: - "Who's coming Saturday?"

/// Which dinner a day phrase refers to.
public enum DayChoice: Equatable, Sendable {
    case next
    case today
    case tomorrow
    /// 1 = Sunday … 7 = Saturday: the next one on or after today.
    case weekday(Int)
}

/// The first dinner on the chosen day. For a weekday, that's the nearest such day from today (today counts).
public func dinner(on choice: DayChoice, in state: DinnerState, today: String) -> DinnerEvent? {
    let upcoming = upcomingEvents(state, today: today)
    switch choice {
    case .next: return upcoming.first
    case .today: return upcoming.first { $0.date == today }
    case .tomorrow: return upcoming.first { $0.date == addDays(today, 1) }
    case .weekday(let w):
        guard let todayW = weekday(of: today) else { return nil }
        let target = addDays(today, (w - todayW + 7) % 7)
        return upcoming.first { $0.date == target }
    }
}

/// What Siri says: who's coming, and anything the host must not forget.
public func whosComingAnswer(_ state: DinnerState, _ ev: DinnerEvent?, dayName: String) -> String {
    guard let ev else { return "Nothing’s planned for \(dayName) yet." }
    let guests = ev.guestIds.compactMap(state.guest)
    var parts: [String] = []
    if guests.isEmpty {
        parts.append("\(eventSummary(ev)) on \(dayName) has no guests yet.")
    } else {
        parts.append("\(joinNames(guests.map(\.name))) \(guests.count == 1 ? "is" : "are") coming \(dayName).")
    }
    let allergies = guests.filter { !$0.allergies.isEmpty }
    if !allergies.isEmpty {
        parts.append(allergies.map { "\($0.name) is allergic to \(joinNames($0.allergies))." }.joined(separator: " "))
    }
    let check = autocheck(state, ev)
    if !check.allergies.isEmpty {
        let clash = check.allergies.map { "\($0.dish.name) (\($0.guest.name), \($0.term))" }
        parts.append("Heads up: \(joinNames(clash)) on the menu.")
    }
    return parts.joined(separator: " ")
}

public func menuAnswer(_ state: DinnerState, _ ev: DinnerEvent?, dayName: String) -> String {
    guard let ev else { return "Nothing’s planned for \(dayName) yet." }
    let dishes = sortedMenu(state, ev).compactMap { state.recipe($0.dishId)?.name }
    if dishes.isEmpty { return "There’s no menu for \(dayName) yet." }
    return "On the menu \(dayName): \(joinNames(dishes))."
}
