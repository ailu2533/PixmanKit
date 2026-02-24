@testable import PixmanKit
import Testing

@Test
func stateTransitionsFollowCStyleSemantics() {
    let accumulator = DirtyRegion32Accumulator(reserveCapacity: 8)

    #expect(accumulator._debugStateTag == .emptyData)
    #expect(accumulator._debugRectCount == 0)

    accumulator.addRect(x: 0, y: 0, width: 10, height: 10)
    #expect(accumulator._debugStateTag == .singleInline)
    #expect(accumulator._debugRectCount == 1)

    accumulator.addRect(x: 100, y: 0, width: 10, height: 10)
    #expect(accumulator._debugStateTag == .heapData)
    #expect(accumulator._debugRectCount == 2)

    accumulator.reset(keepingCapacity: true)
    #expect(accumulator._debugStateTag == .emptyData)
    #expect(accumulator._debugRectCount == 0)
}

@Test
func brokenStateIsStickyAcrossUnionCalls() {
    let accumulator = DirtyRegion32Accumulator(reserveCapacity: 4)

    accumulator._debugForceBrokenState()
    #expect(accumulator._debugStateTag == .brokenData)

    accumulator.addRect(x: 1, y: 2, width: 3, height: 4)
    #expect(accumulator._debugStateTag == .brokenData)
    #expect(accumulator.snapshot().rects.isEmpty)
    #expect(accumulator.snapshot().extents == nil)
}

@Test
func overflowInputsUseCPatternAndCanBeIgnoredByGoodRectCheck() {
    let accumulator = DirtyRegion32Accumulator(reserveCapacity: 2)

    accumulator.addRect(x: Int32.max - 8, y: 0, width: 16, height: 4)

    /* In pixman union_rect, wrapped x2 can invalidate GOOD_RECT and become a copy/no-op. */
    #expect(accumulator._debugStateTag == .emptyData)
    #expect(accumulator.snapshot().rects.isEmpty)
}
