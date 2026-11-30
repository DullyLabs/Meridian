import AppKit
import SwiftUI

/// A borderless panel just above the desktop icons that stands in for a WidgetKit widget, which macOS won't load from an ad hoc signed app.
@MainActor
final class DesktopWidget {
    static let shared = DesktopWidget()
    /// Set by the main window once it has appeared; reopens it after it's closed.
    var openMainWindow: (() -> Void)?
    private var panel: WidgetPanel?

    /// SwiftUI keeps the window's view alive after it closes, so follow the window through AppKit instead. A window
    /// still counts as visible while it closes, so check again once it has.
    private init() {
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeMainNotification, NSWindow.willCloseNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in Task { @MainActor in DesktopWidget.shared.updateDockIcon() } }
        }
    }

    func setVisible(_ visible: Bool) {
        visible ? show() : panel?.orderOut(nil)
        updateDockIcon()
    }

    /// The Dock icon shows while the window is open or minimized, or while neither the widget nor the menu bar clock is up so the app can still be found.
    func updateDockIcon() {
        // Panels (the widget, the menu bar clock's window) don't count as the app's window.
        let windowOpen = NSApp.windows.contains { !($0 is NSPanel) && $0.styleMask.contains(.titled) && ($0.isVisible || $0.isMiniaturized) }
        let menuBarOn = UserDefaults.standard.object(forKey: "showMenuBar") as? Bool ?? true
        NSApp.setActivationPolicy(windowOpen || (panel?.isVisible != true && !menuBarOn) ? .regular : .accessory)
    }

    private func show() {
        if panel == nil { panel = WidgetPanel() }
        panel?.orderFrontRegardless()
    }

    @objc func openMeridian() {
        NSApp.setActivationPolicy(.regular)
        openMainWindow?()
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func hide() {
        UserDefaults.standard.set(false, forKey: "showWidget")
        setVisible(false)
    }
}

/// The widget's panel, kept at its saved top-left corner so it grows down from there when a city is added. It saves the
/// corner whenever it moves and comes back on screen when it resizes or the displays or Dock change. AppKit's frame
/// autosave can't be used: it restores the bottom-left corner while the panel is still empty, and SwiftUI then grows it
/// down from the top, moving it down by its own height on every launch.
final class WidgetPanel: NSPanel {
    static let positionKey = "widgetTopLeft"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // One above Finder's desktop-icon window, which would otherwise take the clicks; still below every app window.
        level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        let host = NSHostingController(rootView: DesktopWidgetView())
        host.sizingOptions = .preferredContentSize
        contentViewController = host
        setContentSize(host.view.fittingSize)
        let visible = NSScreen.main?.visibleFrame ?? .zero
        setFrameTopLeftPoint(defaults.string(forKey: Self.positionKey).map(NSPointFromString) ?? NSPoint(x: visible.minX + 40, y: visible.maxY - 40))
        keepOnScreen()

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(saveTopLeft), name: NSWindow.didMoveNotification, object: self)
        center.addObserver(self, selector: #selector(keepOnScreen), name: NSWindow.didResizeNotification, object: self)
        center.addObserver(self, selector: #selector(keepOnScreen), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func saveTopLeft() {
        defaults.set(NSStringFromPoint(NSPoint(x: frame.minX, y: frame.maxY)), forKey: Self.positionKey)
    }

    @objc private func keepOnScreen() {
        guard let screen = screen ?? NSScreen.main else { return }
        let fitted = Self.onScreen(frame, in: screen.visibleFrame)
        if fitted != frame { setFrame(fitted, display: true) }
    }

    /// `frame` moved the least to fit inside `visible`, the screen less its menu bar and Dock. Too big a frame keeps
    /// its top-left corner on screen.
    static func onScreen(_ frame: NSRect, in visible: NSRect) -> NSRect {
        var frame = frame
        frame.origin.x = max(min(frame.minX, visible.maxX - frame.width), visible.minX)
        frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
        return frame
    }
}

private struct DesktopWidgetView: View {
    @AppStorage("cities") private var stored = City.defaultIDs
    @AppStorage("twelveHour") private var twelveHour = CityTime.uses12Hour(.autoupdatingCurrent)

    var body: some View {
        TimelineView(.everyMinute) { context in
            WorldClockView(date: context.date, cities: City.list(stored), twelveHour: twelveHour)
        }
        .frame(width: 720)
        .padding(10)
        .background(Palette.paper, in: .rect(cornerRadius: 16))
        .overlay(WidgetMouseArea())
    }
}

/// Covers the widget: dragging moves the panel and right-clicking shows its menu. Plain AppKit, because the panel never
/// becomes key or activates the app, which SwiftUI's background dragging and context menus rely on.
private struct WidgetMouseArea: NSViewRepresentable {
    final class MouseView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    }

    func makeNSView(context: Context) -> MouseView {
        let view = MouseView()
        let menu = NSMenu()
        for (title, action) in [("Open Meridian", #selector(DesktopWidget.openMeridian)), ("Hide Widget", #selector(DesktopWidget.hide))] {
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = DesktopWidget.shared
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Meridian", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        view.menu = menu
        return view
    }

    func updateNSView(_: MouseView, context: Context) {}
}
