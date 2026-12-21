import Foundation

/// One zone's local time at one grid column.
struct HourCell: Identifiable {
    let date: Date
    let zone: TimeZone
    let hour: Int
    let minute: Int
    /// The local calendar day differs from the previous column (always true for the first column).
    let newDay: Bool
    /// The sun's elevation in degrees halfway through the hour.
    let elevation: Double
    var id: Date { date }
    /// "MON", in the zone's own calendar.
    var weekday: String { date.formatted(Date.FormatStyle(timeZone: zone).weekday(.abbreviated)).uppercased() }

    /// "14" or "2p".
    func label(twelveHour: Bool) -> String { number(twelveHour: twelveHour) + period(twelveHour: twelveHour) }

    /// "14", or "2" in 12-hour time.
    func number(twelveHour: Bool) -> String { twelveHour ? "\(hour % 12 == 0 ? 12 : hour % 12)" : String(format: "%02d", hour) }

    /// "a" or "p" in 12-hour time.
    func period(twelveHour: Bool) -> String { twelveHour ? (hour < 12 ? "a" : "p") : "" }

    /// A narrow cell's second line, under the hour: the minutes for zones off the hour and the 12-hour period, as
    /// "a", ":30", ":30p" or nothing.
    func detail(twelveHour: Bool) -> String { (minute == 0 ? "" : String(format: ":%02d", minute)) + period(twelveHour: twelveHour) }
}

enum TimeGrid {
    /// Hourly columns from 00:00 to 00:00 in the home zone on the day containing `date`, shifted by `days`.
    /// Daylight saving days have 23 or 25 columns.
    static func dayColumns(home: TimeZone, date: Date, days: Int = 0) -> [Date] {
        let calendar = calendar(home)
        let start = calendar.startOfDay(for: calendar.date(byAdding: .day, value: days, to: date)!)
        return Array(stride(from: start, to: calendar.date(byAdding: .day, value: 1, to: start)!, by: 3600))
    }

    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// Runs of columns whose whole hour falls inside `workday` on a Monday to Friday in every city. UTC is no one's
    /// office, so it's skipped. A half-hour zone's 8:30 or 16:30 column only half overlaps, so it's out.
    static func sharedWorkHours(_ cities: [City], columns: [Date], workday: Range<Int> = 9..<17) -> [ClosedRange<Int>] {
        let calendars = offices(cities).map { calendar($0.timeZone) }
        guard !calendars.isEmpty, !workday.isEmpty else { return [] }
        let open = (workday.lowerBound * 60)...(workday.upperBound * 60 - 60)
        let inside = columns.map { date in
            calendars.allSatisfy { calendar in
                let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
                return (2...6).contains(parts.weekday!) && open.contains(parts.hour! * 60 + parts.minute!)
            }
        }
        return inside.indices.reduce(into: []) { runs, index in
            guard inside[index] else { return }
            if let last = runs.last, last.upperBound == index - 1 { runs[runs.count - 1] = last.lowerBound...index } else { runs.append(index...index) }
        }
    }

    /// Whether to say there are no shared working hours: only with 2+ offices, since one city has nothing to share.
    static func noSharedWorkHours(_ cities: [City], work: [ClosedRange<Int>]) -> Bool {
        offices(cities).count > 1 && work.isEmpty
    }

    private static func offices(_ cities: [City]) -> [City] { cities.filter { $0.zone != "UTC" } }

    static func cells(in zone: TimeZone, columns: [Date], at place: Coordinate) -> [HourCell] {
        let calendar = calendar(zone)
        var previousDay: Int?
        return columns.map { date in
            let parts = calendar.dateComponents([.day, .hour, .minute], from: date)
            defer { previousDay = parts.day }
            return HourCell(date: date, zone: zone, hour: parts.hour!, minute: parts.minute!, newDay: parts.day != previousDay,
                            elevation: Sky.elevation(at: date + 1800, place))
        }
    }

    /// "9:00 AM" or "09:00".
    static func clock(_ date: Date, _ zone: TimeZone, twelveHour: Bool) -> String {
        let style = Date.FormatStyle(locale: locale(twelveHour), timeZone: zone)
        return date.formatted(twelveHour ? style.hour(.defaultDigits(amPM: .abbreviated)).minute() : style.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    /// One line per city for pasting into an invite: "London: Mon, Nov 3, 9:00 AM", plus " - 10:00 AM" when given an
    /// end, with the end's day too when it falls on another day. Plain spaces, since some apps mangle the narrow one before AM.
    static func summary(_ cities: [City], start: Date, end: Date?, twelveHour: Bool) -> String {
        cities.map { city in
            let zone = city.timeZone
            let day = { (date: Date) in date.formatted(Date.FormatStyle(locale: locale(twelveHour), timeZone: zone).weekday(.abbreviated).month(.abbreviated).day()) }
            var line = "\(city.displayName): \(day(start)), \(clock(start, zone, twelveHour: twelveHour))"
            if let end {
                line += " - " + (day(end - 1) == day(start) ? "" : "\(day(end)), ") + clock(end, zone, twelveHour: twelveHour)
            }
            return line
        }
        .joined(separator: "\n")
        .replacingOccurrences(of: "\u{202F}", with: " ")
    }

    /// The hours picked by a click or drag, clamped since a pick made on a longer day can outlast a shorter one
    /// (daylight saving days have 23 or 25 columns); nil when nothing is picked.
    static func picked(_ drag: (from: Int, to: Int)?, columns: Int) -> ClosedRange<Int>? {
        drag.map { (min($0.from, $0.to)...max($0.from, $0.to)).clamped(to: 0...(columns - 1)) }
    }

    /// What Copy puts on the clipboard: the picked hours' start and end in every city, or nil with nothing picked.
    static func copyText(_ cities: [City], columns: [Date], picked: ClosedRange<Int>?, twelveHour: Bool) -> String? {
        picked.map { summary(cities, start: columns[$0.lowerBound], end: columns[$0.upperBound] + 3600, twelveHour: twelveHour) }
    }

    private static func locale(_ twelveHour: Bool) -> Locale { Locale(identifier: twelveHour ? "en_US" : "en_GB") }

    /// How far through `column` the fractional `position` is, or nil when it's in another column.
    static func fraction(_ position: Double?, in column: Int) -> Double? {
        guard let position, Int(position) == column else { return nil }
        return position - Double(column)
    }

    /// Where `date` falls as a fractional column index, e.g. 9.25 a quarter of the way through column 9.
    static func position(of date: Date, in columns: [Date]) -> Double? {
        guard let index = columns.lastIndex(where: { $0 <= date }), date < columns[index] + 3600 else { return nil }
        return Double(index) + date.timeIntervalSince(columns[index]) / 3600
    }

    /// The moment a row's offset describes: the start of the picked hours, or now with nothing picked.
    static func shownTime(columns: [Date], range: ClosedRange<Int>?, now: Date) -> Date {
        range.map { columns[$0.lowerBound] } ?? now
    }

    /// Seconds `zone` is ahead of `home` at `date`, which a daylight saving change on either side can move during a day.
    static func offset(between zone: TimeZone, and home: TimeZone, at date: Date) -> Int {
        zone.secondsFromGMT(for: date) - home.secondsFromGMT(for: date)
    }

    /// Each row's badge: "" for home, "0" when level with it, else "+2:30" or "−11".
    static func offsetBadges(_ zones: [TimeZone], at date: Date) -> [String] {
        zones.indices.map { $0 == 0 ? "" : offset(offset(between: zones[$0], and: zones[0], at: date)) ?? "0" }
    }

    /// "UTC+5:30", "UTC-8" or "UTC".
    static func utcOffset(_ zone: TimeZone, at date: Date) -> String {
        "UTC" + (offset(zone.secondsFromGMT(for: date)) ?? "")
    }

    /// "+5:30", "−7", or nil for no offset.
    static func offset(_ seconds: Int) -> String? {
        let minutes = seconds / 60
        guard minutes != 0 else { return nil }
        let sign = minutes > 0 ? "+" : "\u{2212}"
        return "\(sign)\(abs(minutes) / 60)" + (minutes % 60 == 0 ? "" : String(format: ":%02d", abs(minutes) % 60))
    }
}

/// Which day the grid shows, and which hours are picked or under the pointer.
struct GridState {
    var dayOffset = 0
    var drag: (from: Int, to: Int)?
    /// The single hour clicked last, so clicking it again clears the selection.
    var lastClick: Int?
    var hovered: Int?

    /// The picked hours, else the hovered one, or nil to show the live time. Clamped, since a selection made on a
    /// longer day can outlast it (daylight saving days have 23 or 25 columns).
    func selection(columns: Int) -> ClosedRange<Int>? {
        (drag.map { min($0.from, $0.to)...max($0.from, $0.to) } ?? hovered.map { $0...$0 })?.clamped(to: 0...(columns - 1))
    }

    /// Today's page with nothing picked, so Today has nothing to do.
    var atNow: Bool { dayOffset == 0 && drag == nil }

    mutating func goToNow() { dayOffset = 0; drag = nil; lastClick = nil }

    /// Clicking the single selected hour again clears the selection.
    mutating func endDrag() {
        if let drag, drag.from == drag.to, drag.from == lastClick { self.drag = nil; lastClick = nil }
        else { lastClick = drag.flatMap { $0.from == $0.to ? $0.from : nil } }
    }
}
