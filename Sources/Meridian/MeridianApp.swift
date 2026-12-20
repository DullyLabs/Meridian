import ServiceManagement
import SwiftUI

/// Compare up to five time zones hour by hour, like World Time Buddy. The first zone is the home zone.
@main
struct MeridianApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage("showWidget") private var showWidget = true
    @AppStorage("showMenuBar") private var showMenuBar = true
    @State private var openAtLogin = Self.loginItemOn

    var body: some Scene {
        Window("Meridian", id: "main") {
            // At 960 points a 25-hour day's cells are 22.7 points wide, and "12p" needs 19.6.
            TimeGridView().frame(minWidth: 960, minHeight: 420)
                .background(FrameAutosave(key: "MainWindowFrame"))
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in openAtLogin = Self.loginItemOn }
        }
        .defaultSize(width: 1280, height: 560)
        .commands {
            CommandGroup(after: .appSettings) {
                Toggle("Desktop Widget", isOn: Binding(get: { showWidget }, set: { showWidget = $0; DesktopWidget.shared.setVisible($0) }))
                    .keyboardShortcut("d")
                Toggle("Menu Bar Clock", isOn: menuBarShown)
                Toggle("Open at Login", isOn: Binding(get: { openAtLogin }, set: setOpenAtLogin))
            }
        }
        MenuBarExtra(isInserted: menuBarShown) { MenuBarClockView() } label: { MenuBarLabel() }
            .menuBarExtraStyle(.window)
    }

    /// Also written by macOS when the item is Command-dragged out of the menu bar, so the Dock icon can come back.
    private var menuBarShown: Binding<Bool> {
        Binding(get: { showMenuBar }, set: { showMenuBar = $0; DesktopWidget.shared.updateDockIcon() })
    }

    /// Registered counts as on even while it waits for approval, so the toggle can still turn it off.
    private static var loginItemOn: Bool { [.enabled, .requiresApproval].contains(SMAppService.mainApp.status) }

    /// An ad hoc signed app may need approving in System Settings › Login Items, so open it there when asked.
    private func setOpenAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        try? on ? service.register() : service.unregister()
        if on && service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        openAtLogin = Self.loginItemOn
    }
}

/// Shows the widget at launch, and keeps the app running when the window closes so the widget stays up.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        if UserDefaults.standard.object(forKey: "showWidget") as? Bool ?? true { DesktopWidget.shared.setVisible(true) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening the app again (Finder, Spotlight, Dock) shows its window, even with no Dock icon or menu bar item to click.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        DesktopWidget.shared.openMeridian()
        return false
    }
}

struct TimeGridView: View {
    private static let rowHeight: CGFloat = 52
    private static let rowPitch = Double(rowHeight + 4)
    private static let infoWidth: CGFloat = 300

    @AppStorage("cities") private var stored = City.defaultIDs
    @AppStorage("twelveHour") private var twelveHour = CityTime.uses12Hour(.autoupdatingCurrent)
    @Environment(\.openWindow) private var openWindow
    @State private var grid: GridState
    @State private var adding = false
    @GestureState private var rowDrag: RowDrag?
    @State private var columnX: CGFloat = 0
    @FocusState private var gridFocused: Bool

    init(grid: GridState = GridState()) { _grid = State(initialValue: grid) }

    private var cities: [City] { City.list(stored) }
    private func save(_ cities: [City]) { stored = cities.map(\.id).joined(separator: "\n") }

    var body: some View {
        TimelineView(.everyMinute) { context in
            let cities = cities
            let columns = TimeGrid.dayColumns(home: cities.first?.timeZone ?? .current, date: context.date, days: grid.dayOffset)
            let position = TimeGrid.position(of: context.date, in: columns)
            let work = TimeGrid.sharedWorkHours(cities, columns: columns)
            let range = grid.selection(columns: columns.count)
            // Only an explicit pick is copied, never the hovered or current hour.
            let copyText = TimeGrid.copyText(cities, columns: columns, picked: TimeGrid.picked(grid.drag, columns: columns.count), twelveHour: twelveHour)
            VStack(spacing: 18) {
                toolbar(cities: cities, columns: columns, noWork: TimeGrid.noSharedWorkHours(cities, work: work), copyText: copyText)
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(spacing: 4) {
                        ForEach(Array(cities.enumerated()), id: \.element.id) { index, city in
                            info(index: index, city: city, cities: cities, columns: columns, range: range, now: context.date, live: grid.dayOffset == 0)
                        }
                    }
                    .frame(width: Self.infoWidth)
                    timeline(cities: cities, columns: columns, now: position, range: range, work: work, copyText: copyText)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
        }
        .foregroundStyle(Palette.ink)
        .background(Palette.paper)
        .onAppear {
            DesktopWidget.shared.openMainWindow = { openWindow(id: "main") }
            DesktopWidget.shared.updateDockIcon()
        }
    }

    private func toolbar(cities: [City], columns: [Date], noWork: Bool, copyText: String?) -> some View {
        HStack {
            Button("Today") { grid.goToNow() }
                .keyboardShortcut("t").help("Go to now (⌘T)").disabled(grid.atNow)
            Button { grid.dayOffset -= 1 } label: { Image(systemName: "chevron.left") }
            Button { grid.dayOffset += 1 } label: { Image(systemName: "chevron.right") }
            Text(columns[0].formatted(Date.FormatStyle(timeZone: cities.first?.timeZone ?? .current).weekday(.wide).day().month(.wide)))
                .caps(13)
            if noWork { Text("No shared working hours").caps(11).foregroundStyle(Palette.secondary) }
            Spacer()
            Picker("", selection: $twelveHour) { Text("am pm").tag(true); Text("24").tag(false) }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            Button("Copy", systemImage: "doc.on.doc") { copyText.map(copy) }
                .disabled(copyText == nil)
                .help(copyText == nil ? "Click or drag across hours to pick a time to copy" : "Copy the picked time in every city (⌘C)")
            // Stays enabled at the limit, so a click explains it instead of doing nothing.
            let full = City.limitMessage(count: cities.count)
            Button("Add City", systemImage: "plus") { adding = true }
                .help(full ?? "Search for a city to compare")
                .popover(isPresented: $adding) {
                    if let full {
                        Text(full).padding(12).frame(width: 260)
                    } else {
                        CityPicker(added: cities) { save(cities + [$0]); adding = false }
                    }
                }
        }
    }

    /// Left and middle columns: offset to home, city with its live time, and the selected range in that zone, or on
    /// today's page the live time in large when nothing is selected.
    private func info(index: Int, city: City, cities: [City], columns: [Date], range: ClosedRange<Int>?, now: Date, live: Bool) -> some View {
        let zone = city.timeZone
        let badges = TimeGrid.offsetBadges(cities.map(\.timeZone), at: TimeGrid.shownTime(columns: columns, range: range, now: now))
        return HStack(spacing: 8) {
            OffsetBadge(index: index, badges: badges).foregroundStyle(Palette.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(city.displayName).caps(12)
                Text([clock(now, zone), city.zone == "UTC" ? nil : TimeGrid.utcOffset(zone, at: now)].compactMap { $0 }.joined(separator: " · "))
                    .caps(10).minimumScaleFactor(0.8).foregroundStyle(Color.now)
            }
            .frame(width: 110, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(city.displayName), now \(clock(now, zone))")
            if let start = range.map({ columns[$0.lowerBound] }) ?? (live ? now : nil) {
                let end = range.map { columns[$0.upperBound] + 3600 }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        numerals(start, zone)
                        if let end {
                            Text("–").font(.system(size: 16, weight: .light))
                            numerals(end, zone)
                        }
                    }
                    let days = [start, (end ?? start + 1) - 1].map { $0.formatted(Date.FormatStyle(timeZone: zone).weekday(.abbreviated).month(.abbreviated).day()) }
                    Text(days[0] == days[1] ? days[0] : days.joined(separator: " \u{2192} "))
                        .caps(10).foregroundStyle(Palette.secondary)
                }
                .lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            Menu {
                Button("Move Up") { move(index, by: -1, in: cities) }.disabled(index == 0)
                Button("Move Down") { move(index, by: 1, in: cities) }.disabled(index == cities.count - 1)
                Button("Remove", role: .destructive) { save(cities.filter { $0.id != city.id }) }.disabled(cities.count == 1)
            } label: { Image(systemName: "ellipsis") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
        .frame(height: Self.rowHeight)
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minX } action: { columnX = $0 }
        .shifted(row: index, by: rowDrag, count: cities.count, pitch: Self.rowPitch)
        // Past 3 points, as the HIG asks, so a click still opens ⋯.
        .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .updating($rowDrag) { value, state, _ in state = RowDrag(from: index, dy: value.translation.height) }
            .onEnded { value in
                // Letting go outside the column cancels the move.
                guard (columnX...(columnX + Self.infoWidth)).contains(value.location.x) else { return }
                withAnimation(.snappy) { save(RowDrag(from: index, dy: value.translation.height).apply(to: cities, pitch: Self.rowPitch)) }
            })
        .accessibilityAction(named: "Move Up") { if index > 0 { move(index, by: -1, in: cities) } }
        .accessibilityAction(named: "Move Down") { if index < cities.count - 1 { move(index, by: 1, in: cities) } }
    }

    private func clock(_ date: Date, _ zone: TimeZone) -> String { TimeGrid.clock(date, zone, twelveHour: twelveHour) }

    /// "9:00 AM" as heavy hours, light minutes and a small period.
    private func numerals(_ date: Date, _ zone: TimeZone) -> some View {
        let parts = clock(date, zone).split(maxSplits: 1, whereSeparator: \.isWhitespace).map(String.init)
        return Numerals(time: parts[0], period: parts.count > 1 ? parts[1] : nil, size: 22)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func timeline(cities: [City], columns: [Date], now: Double?, range: ClosedRange<Int>?, work: [ClosedRange<Int>], copyText: String?) -> some View {
        VStack(spacing: 4) {
            ForEach(Array(cities.enumerated()), id: \.element.id) { row, city in
                HStack(spacing: HourCellView.gap) {
                    let cells = TimeGrid.cells(in: city.timeZone, columns: columns, at: city.coordinate)
                    ForEach(Array(cells.enumerated()), id: \.element.id) { index, cell in
                        HourCellView(cell: cell, previous: index > 0 ? cells[index - 1] : nil, now: TimeGrid.fraction(now, in: index), twelveHour: twelveHour, large: true)
                    }
                }
                .frame(height: Self.rowHeight)
                .shifted(row: row, by: rowDrag, count: cities.count, pitch: Self.rowPitch)
            }
        }
        .overlay(alignment: .bottomLeading) {
            // Hours inside 9 to 5 for everyone, as a green bar under the grid so the sun colours stay as they are.
            GeometryReader { proxy in
                let width = proxy.size.width / CGFloat(columns.count)
                ForEach(work, id: \.lowerBound) { hours in
                    let label = "Working hours for everyone: \(clock(columns[hours.lowerBound], cities[0].timeZone)) - \(clock(columns[hours.upperBound] + 3600, cities[0].timeZone))"
                    Capsule().fill(.green)
                        .frame(width: width * CGFloat(hours.count) - HourCellView.gap, height: 6)
                        .help(label).accessibilityLabel(label)
                        .offset(x: width * CGFloat(hours.lowerBound), y: proxy.size.height + 6)
                }
            }
        }
        .overlay {
            GeometryReader { proxy in
                let width = proxy.size.width / CGFloat(columns.count)
                if let range {
                    // Cells sit on a pitch of their width plus the gap, so the box hugs them 2 points out.
                    let pitch = (proxy.size.width + HourCellView.gap) / CGFloat(columns.count)
                    RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.ink, lineWidth: 2)
                        .frame(width: pitch * CGFloat(range.count) - HourCellView.gap + 4)
                        .padding(.vertical, -2)
                        .offset(x: pitch * CGFloat(range.lowerBound) - 2)
                }
                Color.clear.contentShape(.rect)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let column = { (x: CGFloat) in min(max(Int(x / width), 0), columns.count - 1) }
                            grid.drag = (column(value.startLocation.x), column(value.location.x))
                        }
                        .onEnded { _ in gridFocused = true; grid.endDrag() })
                    .onContinuousHover { phase in
                        if case .active(let point) = phase { grid.hovered = min(max(Int(point.x / width), 0), columns.count - 1) } else { grid.hovered = nil }
                    }
                    // Focus lets Edit › Copy and ⌘C reach the pick; with nothing picked they stay disabled.
                    .focusable().focusEffectDisabled().focused($gridFocused)
                    .onCopyCommand(perform: copyText.map { text in { [NSItemProvider(object: text as NSString)] } })
                    .contextMenu {
                        if let range {
                            let start = columns[range.lowerBound], end = columns[range.upperBound] + 3600
                            Button("Copy Start Time") { copy(TimeGrid.summary(cities, start: start, end: nil, twelveHour: twelveHour)) }
                            Button("Copy Start and End Times") { copy(TimeGrid.summary(cities, start: start, end: end, twelveHour: twelveHour)) }
                        }
                    }
            }
        }
        .nowColumn()
        .overlay {
            // The selection's length, above the now line so the line never runs through it.
            GeometryReader { proxy in
                if let range {
                    let width = proxy.size.width / CGFloat(columns.count)
                    Text("\(range.count) hour\(range.count == 1 ? "" : "s")").font(.caption2.bold()).foregroundStyle(Palette.paper)
                        .padding(.horizontal, 6).padding(.vertical, 1).background(Palette.ink, in: .capsule).fixedSize()
                        .position(x: width * (CGFloat(range.lowerBound) + CGFloat(range.count) / 2), y: -12)
                }
            }
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity)
    }

    private func move(_ index: Int, by step: Int, in cities: [City]) {
        var cities = cities
        cities.swapAt(index, index + step)
        save(cities)
    }
}

private extension View {
    /// A row's place while a city is dragged: the dragged row follows the pointer on top, the others slide aside.
    func shifted(row: Int, by drag: RowDrag?, count: Int, pitch: Double) -> some View {
        let dragged = drag?.from == row
        return offset(y: drag?.offset(row: row, pitch: pitch, count: count) ?? 0)
            .zIndex(dragged ? 1 : 0)
            .animation(dragged ? nil : .snappy, value: drag)
    }
}

private struct CityPicker: View {
    let added: [City]
    let pick: (City) -> Void
    @State private var query = ""
    @State private var highlighted = 0
    @FocusState private var searching: Bool

    var body: some View {
        let results = Array(City.search(query, excluding: added).prefix(50))
        VStack(spacing: 8) {
            TextField("Search cities", text: $query).textFieldStyle(.roundedBorder)
                .focused($searching)
                .onSubmit { if results.indices.contains(highlighted) { pick(results[highlighted]) } }
                .onKeyPress(.downArrow) { move(1, in: results) }
                .onKeyPress(.upArrow) { move(-1, in: results) }
            ScrollViewReader { proxy in
                List(Array(results.enumerated()), id: \.element.id) { index, city in
                    Button { pick(city) } label: {
                        Group {
                            if city.isLocal {
                                Label { Text(City.localTitle) + Text("  \(city.displayName)").foregroundStyle(.secondary) } icon: { Image(systemName: "location.fill") }
                            } else {
                                Text(city.name)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(index == highlighted ? RoundedRectangle(cornerRadius: 5).fill(Color.accentColor.opacity(0.25)) : nil)
                }
                .overlay { if results.isEmpty && !query.isEmpty { ContentUnavailableView.search(text: query) } }
                .onChange(of: highlighted) { if results.indices.contains(highlighted) { proxy.scrollTo(results[highlighted].id) } }
            }
        }
        .padding(12).frame(width: 260, height: 320)
        .onChange(of: query) { highlighted = 0 }
        .defaultFocus($searching, true)
        .onAppear { searching = true }
    }

    private func move(_ step: Int, in results: [City]) -> KeyPress.Result {
        highlighted = min(max(highlighted + step, 0), max(results.count - 1, 0))
        return .handled
    }
}

/// A row's offset to home, as wide as the widest badge in the list so every city name starts at the same x.
struct OffsetBadge: View {
    let index: Int
    let badges: [String]

    var body: some View {
        ZStack {
            ForEach(badges.indices, id: \.self) { Text(badges[$0]).hidden() }
            if index == 0 { Image(systemName: "house.fill") } else { Text(badges[index]) }
        }
        .caps(12).monospacedDigit().fixedSize().frame(minWidth: 36)
    }
}
