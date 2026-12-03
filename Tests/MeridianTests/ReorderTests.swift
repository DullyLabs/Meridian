import Testing
@testable import Meridian

struct ReorderTests {
    private let pitch = 56.0

    @Test func testDragTargetsNearestRowWithinTheList() {
        #expect(RowDrag(from: 4, dy: -3 * pitch).target(pitch: pitch, count: 5) == 1)
        #expect(RowDrag(from: 1, dy: 1.6 * pitch).target(pitch: pitch, count: 5) == 3)
        #expect(RowDrag(from: 2, dy: -999).target(pitch: pitch, count: 5) == 0)
        #expect(RowDrag(from: 2, dy: 999).target(pitch: pitch, count: 5) == 4)
        #expect(RowDrag(from: 2, dy: 20).target(pitch: pitch, count: 5) == 2)
    }

    @Test func testRowsMakeRoomWhileDragging() {
        let up = RowDrag(from: 3, dy: -2 * pitch - 10)
        #expect((0..<5).map { up.offset(row: $0, pitch: pitch, count: 5) } == [0, pitch, pitch, -2 * pitch - 10, 0])
        // The dragged row stops at the ends of the list.
        #expect(RowDrag(from: 0, dy: -40).offset(row: 0, pitch: pitch, count: 5) == 0)
    }

    /// Issue #16: one drag moves the bottom row to just under home.
    @Test func testApplyMovesOneItem() {
        #expect(RowDrag(from: 4, dy: -3 * pitch).apply(to: Array("abcde"), pitch: pitch) == Array("aebcd"))
        #expect(RowDrag(from: 0, dy: 2 * pitch).apply(to: Array("abcde"), pitch: pitch) == Array("bcade"))
        #expect(RowDrag(from: 2, dy: 10).apply(to: Array("abcde"), pitch: pitch) == Array("abcde"))
    }
}
