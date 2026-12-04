import SwiftUI

/// Saves the window's frame under `key` and restores it when the window opens. SwiftUI restores a window's size only
/// through state restoration, which macOS skips when "Close windows when quitting an application" is on.
struct FrameAutosave: NSViewRepresentable {
    let key: String

    func makeNSView(context: Context) -> NSView { Probe(key: key) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Probe: NSView {
        let key: String
        private var memory: WindowFrameMemory?

        init(key: String) {
            self.key = key
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            memory = window.map { WindowFrameMemory(window: $0, key: key) }
        }
    }
}

/// Restores `window`'s saved frame and saves it again as the window closes or the app quits, so sizes SwiftUI sets on
/// its own are never kept.
@MainActor
final class WindowFrameMemory: NSObject {
    private weak var window: NSWindow?
    private let key: String
    private let defaults: UserDefaults

    init(window: NSWindow, key: String, defaults: UserDefaults = .standard) {
        self.window = window
        self.key = key
        self.defaults = defaults
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(save), name: NSWindow.willCloseNotification, object: window)
        center.addObserver(self, selector: #selector(saveIfOpen), name: NSApplication.willTerminateNotification, object: nil)
        // After SwiftUI has given the window its default size, so the saved one wins.
        Task { [weak self] in self?.restore() }
    }

    private func restore() {
        guard let window, let saved = defaults.string(forKey: key) else { return }
        var frame = NSRectFromString(saved)
        // The screen it was left on, or the one it's on now if that screen is gone.
        let screen = NSScreen.screens.max { $0.frame.intersection(frame).area < $1.frame.intersection(frame).area }
            .flatMap { $0.frame.intersects(frame) ? $0 : nil } ?? window.screen ?? NSScreen.main
        if let visible = screen?.visibleFrame { frame = WidgetPanel.onScreen(frame, in: visible) }
        window.setFrame(frame, display: true)
    }

    /// A closed window SwiftUI still holds must not overwrite the frame its reopened copy saves.
    @objc private func saveIfOpen() {
        if window?.isVisible == true { save() }
    }

    @objc private func save() {
        if let window, !window.styleMask.contains(.fullScreen) { defaults.set(NSStringFromRect(window.frame), forKey: key) }
    }
}

private extension NSRect {
    var area: CGFloat { isNull ? 0 : width * height }
}
