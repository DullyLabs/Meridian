import Foundation

/// A place to show the time for: a named city in a time zone, or this Mac's own time zone.
struct City: Identifiable, Hashable {
    static let local = City(name: "", zone: localID)
    /// Most cities the window shows.
    static let limit = 5
    static let defaults: [City] = [.local] + ["London", "New York", "Tokyo", "UTC"].compactMap { name in all.first { $0.name == name } }

    /// The `cities` setting the window, widget and menu bar clock share: city IDs, one per line.
    static let defaultIDs = defaults.map(\.id).joined(separator: "\n")

    private static let localID = "local"

    /// Why no more cities can be added, or nil when one can.
    static func limitMessage(count: Int) -> String? {
        count >= limit ? "Meridian shows up to \(limit) cities. Remove one with ⋯ › Remove to add another." : nil
    }

    static func list(_ ids: String) -> [City] { ids.split(separator: "\n").compactMap { City(id: String($0)) } }

    let name: String
    let zone: String

    var id: String { zone == Self.localID ? zone : "\(name)|\(zone)" }
    var isLocal: Bool { zone == Self.localID }
    var timeZone: TimeZone { isLocal ? .autoupdatingCurrent : TimeZone(identifier: zone) ?? .current }
    var displayName: String { isLocal ? Self.cityName(TimeZone.autoupdatingCurrent.identifier) : name }

    init(name: String, zone: String) {
        self.name = name
        self.zone = zone
    }

    init?(id: String) {
        if id == Self.localID { self = .local; return }
        let parts = id.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2, TimeZone(identifier: parts[1]) != nil else { return nil }
        self.init(name: parts[0], zone: parts[1])
    }

    /// "New York" -> "NY", "London" -> "LON", for the menu bar.
    var shortName: String {
        let words = displayName.split(separator: " ")
        return (words.count > 1 ? String(words.compactMap(\.first)) : String(displayName.prefix(3))).uppercased()
    }

    static let localTitle = "My Location"

    /// Cities matching `query` (all of them when it's empty), without those already `added`; My Location first,
    /// then exact name, name prefix, word prefix, name contains, and last cities that only share the zone ("Canberra" for "Sydney").
    static func search(_ query: String, excluding added: [City] = []) -> [City] {
        let query = query.trimmingCharacters(in: .whitespaces)
        let matches = { (texts: [String]) in query.isEmpty || texts.contains { $0.localizedStandardContains(query) } }
        let mine = !added.contains(.local) && matches([localTitle, City.local.displayName]) ? [City.local] : []
        let found = all.filter { !added.contains($0) && matches([$0.name, $0.zone]) }
        guard !query.isEmpty else { return mine + found }
        let ranked = Dictionary(grouping: found) { rank($0.name, query) }
        return mine + ranked.keys.sorted().flatMap { ranked[$0]! }
    }

    private static func rank(_ name: String, _ query: String) -> Int {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let starts = { (text: Substring) in text.range(of: query, options: options.union(.anchored)) != nil }
        if name.compare(query, options: options) == .orderedSame { return 0 }
        if starts(name[...]) { return 1 }
        if name.split(separator: " ").dropFirst().contains(where: starts) { return 2 }
        return name.localizedStandardContains(query) ? 3 : 4
    }

    /// "America/Argentina/Buenos_Aires" -> "Buenos Aires", with legacy zone names given their current spelling.
    static func cityName(_ zone: String) -> String {
        let name = zone.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? zone
        return renamed[name] ?? name
    }

    private static let renamed = ["Calcutta": "Kolkata", "Katmandu": "Kathmandu", "Rangoon": "Yangon", "Kiev": "Kyiv", "Saigon": "Ho Chi Minh"]

    /// Big cities that share a time zone named after another city, with their own coordinates for the sky colours.
    private static let aliases: [String: (zone: String, latitude: Double, longitude: Double)] = [
        "San Francisco": ("America/Los_Angeles", 37.77, -122.42), "Seattle": ("America/Los_Angeles", 47.61, -122.33),
        "Las Vegas": ("America/Los_Angeles", 36.17, -115.14), "Washington": ("America/New_York", 38.91, -77.04),
        "Boston": ("America/New_York", 42.36, -71.06), "Miami": ("America/New_York", 25.76, -80.19),
        "Atlanta": ("America/New_York", 33.75, -84.39), "Austin": ("America/Chicago", 30.27, -97.74),
        "Dallas": ("America/Chicago", 32.78, -96.80), "Houston": ("America/Chicago", 29.76, -95.37),
        "Montreal": ("America/Toronto", 45.50, -73.57), "Rio de Janeiro": ("America/Sao_Paulo", -22.91, -43.17),
        "Mumbai": ("Asia/Kolkata", 19.08, 72.88), "Delhi": ("Asia/Kolkata", 28.61, 77.21), "Bangalore": ("Asia/Kolkata", 12.97, 77.59),
        "Beijing": ("Asia/Shanghai", 39.90, 116.41), "Shenzhen": ("Asia/Shanghai", 22.54, 114.06), "Abu Dhabi": ("Asia/Dubai", 24.45, 54.38),
        "Hanoi": ("Asia/Ho_Chi_Minh", 21.03, 105.85), "Kyoto": ("Asia/Tokyo", 35.01, 135.77), "Osaka": ("Asia/Tokyo", 34.69, 135.50),
        "Canberra": ("Australia/Sydney", -35.28, 149.13), "Barcelona": ("Europe/Madrid", 41.39, 2.17), "Milan": ("Europe/Rome", 45.46, 9.19),
        "Munich": ("Europe/Berlin", 48.14, 11.58), "Geneva": ("Europe/Zurich", 46.20, 6.14), "Edinburgh": ("Europe/London", 55.95, -3.19),
        "Manchester": ("Europe/London", 53.48, -2.24), "Wellington": ("Pacific/Auckland", -41.29, 174.78), "UTC": ("UTC", 0, 0),
    ]

    /// Where the sun is judged from: the alias's own city, else the zone's main city.
    var coordinate: Coordinate {
        if let alias = Self.aliases[displayName], alias.zone == timeZone.identifier { return Coordinate(latitude: alias.latitude, longitude: alias.longitude) }
        return Sky.coordinate(for: timeZone)
    }

    static let all: [City] = {
        // Current names first, so "Kolkata" gets Asia/Kolkata rather than the old Asia/Calcutta.
        let zones = TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") && !$0.hasPrefix("Etc/") }
            .sorted { Sky.links[$0] == nil && Sky.links[$1] != nil }
        let cities = zones.map { City(name: cityName($0), zone: $0) } + aliases.map { City(name: $0.key, zone: $0.value.zone) }
        var seen = Set<String>()
        return cities.filter { seen.insert($0.name).inserted }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }()
}

/// A city row being dragged to a new place in the list, `dy` points from where it started.
struct RowDrag: Equatable {
    let from: Int
    let dy: Double

    /// The row it lands on: the nearest one to the pointer, within the list.
    func target(pitch: Double, count: Int) -> Int { min(max(from + Int((dy / pitch).rounded()), 0), count - 1) }

    /// How far row `row` shifts while dragging: the dragged row follows the pointer, the rows it passes make room.
    func offset(row: Int, pitch: Double, count: Int) -> Double {
        let target = target(pitch: pitch, count: count)
        if row == from { return min(max(dy, -Double(from) * pitch), Double(count - 1 - from) * pitch) }
        if from < row, row <= target { return -pitch }
        if target <= row, row < from { return pitch }
        return 0
    }

    /// `items` with the dragged one moved to its target.
    func apply<T>(to items: [T], pitch: Double) -> [T] {
        // The list can change mid-drag (a city removed elsewhere), leaving the index stale.
        guard items.indices.contains(from) else { return items }
        var items = items
        items.insert(items.remove(at: from), at: target(pitch: pitch, count: items.count))
        return items
    }
}
