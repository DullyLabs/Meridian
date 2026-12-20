import AppKit
import SwiftUI
import Testing
@testable import Meridian

@MainActor
struct OffsetBadgeTests {
    private func width(_ view: some View) -> CGFloat { NSHostingView(rootView: view).fittingSize.width }

    @Test func testBadgesForHalfHourCities() {
        let zones = ["Asia/Singapore", "Asia/Kathmandu", "Australia/Adelaide", "America/St_Johns", "Asia/Shanghai"].map { TimeZone(identifier: $0)! }
        let december = ISO8601DateFormatter().date(from: "2026-12-20T12:00:00Z")!
        #expect(TimeGrid.offsetBadges(zones, at: december) == ["", "\u{2212}2:15", "+2:30", "\u{2212}11:30", "0"])
        #expect(TimeGrid.offset(89100) == "+24:45")
    }

    @Test func testBadgeFitsItsWidestOffset() {
        let badges = ["", "\u{2212}2:15", "+2:30", "\u{2212}11:30"]
        let widest = width(Text(badges[3]).caps(12).monospacedDigit().fixedSize())
        let rows = badges.indices.map { width(OffsetBadge(index: $0, badges: badges)) }
        #expect(rows.allSatisfy { $0 >= widest })
        // Same width in every row, so the city names line up.
        #expect(Set(rows).count == 1)
        // Whole-hour lists keep the old 36 pt column.
        #expect(width(OffsetBadge(index: 1, badges: ["", "+1", "+1", "0", "0"])) == 36)
    }
}
