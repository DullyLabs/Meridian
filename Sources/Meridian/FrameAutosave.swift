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
            // Once SwiftUI has given the window its default size, so that size neither wins nor gets saved.
            Task { @MainActor [weak self, weak window, key] in
                guard let self, let window, self.window === window else { return }
                if let saved = UserDefaults.standard.string(forKey: key) { window.setFrame(from: saved) }
                observers = [NSWindow.didResizeNotification, NSWindow.didMoveNotification].map {
                    NotificationCenter.default.addObserver(forName: $0, object: window, queue: .main) { [weak window] _ in
                        MainActor.assumeIsolated { window.map { UserDefaults.standard.set($0.frameDescriptor, forKey: key) } }
                    }
                }
            }
        }
    }
}
