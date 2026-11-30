import AppKit
import Testing
@testable import Meridian

@MainActor
struct DesktopWidgetTests {
    @Test func testWidgetReopensWhereItWasLeft() throws {
        let defaults = try #require(UserDefaults(suiteName: "DesktopWidgetTests"))
        defaults.removePersistentDomain(forName: "DesktopWidgetTests")
        let topLeft = NSPoint(x: 200, y: 900)

        let first = WidgetPanel(defaults: defaults)
        first.setFrameTopLeftPoint(topLeft)
        first.close()
        // Quit and reopen, three times.
        for _ in 1...3 {
            let panel = WidgetPanel(defaults: defaults)
            // Let SwiftUI size it.
            RunLoop.main.run(until: Date() + 0.5)
            print("frame after relaunch:", panel.frame)
            #expect(panel.frame.height > 100)
            #expect(NSPoint(x: panel.frame.minX, y: panel.frame.maxY) == topLeft)
            panel.close()
        }
    }

    @Test func testWidgetComesBackOnScreen() {
        let visible = NSRect(x: 0, y: 80, width: 2560, height: 1335)
        // Under the Dock: moves up just enough.
        #expect(WidgetPanel.onScreen(NSRect(x: 120, y: -100, width: 740, height: 256), in: visible) == NSRect(x: 120, y: 80, width: 740, height: 256))
        // Off the top right: moves down and left.
        #expect(WidgetPanel.onScreen(NSRect(x: 2400, y: 1300, width: 740, height: 256), in: visible) == NSRect(x: 1820, y: 1159, width: 740, height: 256))
        // Already on screen: stays put.
        #expect(WidgetPanel.onScreen(NSRect(x: 500, y: 500, width: 740, height: 256), in: visible) == NSRect(x: 500, y: 500, width: 740, height: 256))
        // Taller than the screen: keeps its top on screen.
        #expect(WidgetPanel.onScreen(NSRect(x: 0, y: 0, width: 740, height: 2000), in: visible).maxY == visible.maxY)
    }
}
