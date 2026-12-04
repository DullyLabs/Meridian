import AppKit
import Testing
@testable import Meridian

@MainActor
struct WindowFrameMemoryTests {
    @Test func testMainWindowReopensAtTheSizeItWasLeft() async throws {
        let defaults = try #require(UserDefaults(suiteName: "WindowFrameMemoryTests"))
        defaults.removePersistentDomain(forName: "WindowFrameMemoryTests")
        let left = NSRect(x: 100, y: 100, width: 1470, height: 690)

        func open() async throws -> (NSWindow, WindowFrameMemory) {
            // SwiftUI opens the window at its default size every launch.
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 450), styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let memory = WindowFrameMemory(window: window, key: "MainWindowFrame", defaults: defaults)
            try await Task.sleep(for: .milliseconds(200))
            return (window, memory)
        }

        let (first, firstMemory) = try await open()
        first.setFrame(left, display: false)
        first.close()
        _ = firstMemory
        // Quit and reopen, twice.
        for _ in 1...2 {
            let (window, memory) = try await open()
            print("frame after relaunch:", window.frame)
            #expect(window.frame.size == left.size)
            window.close()
            _ = memory
        }
    }
}
