import SwiftUI

/// Saves the window's frame under `key` and restores it when the window opens. SwiftUI restores a window's size only
/// through state restoration, which macOS skips when "Close windows when quitting an application" is on.
struct FrameAutosave: NSViewRepresentable {
    let key: String

    func makeNSView(context: Context) -> NSView { Probe(key: key) }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Probe: NSView {
        let key: String
        private var observers: [NSObjectProtocol] = []

        init(key: String) {
            self.key = key
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            // Saved only as the window closes or the app quits, so sizes SwiftUI sets on its own are never kept.
            let save: @Sendable (Notification) -> Void = { [weak window, key] _ in
                MainActor.assumeIsolated {
                    if let window, !window.styleMask.contains(.fullScreen) { UserDefaults.standard.set(window.frameDescriptor, forKey: key) }
                }
            }
            observers = [
                NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main, using: save),
                NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main, using: save),
            ]
            // After SwiftUI has given the window its default size, so the saved one wins.
            Task { @MainActor [weak window, key] in
                if let window, let saved = UserDefaults.standard.string(forKey: key) { window.setFrame(from: saved) }
            }
        }
    }
}
