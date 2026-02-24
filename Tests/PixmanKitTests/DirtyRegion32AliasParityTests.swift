@testable import PixmanKit
import Testing

@Test
func aliasPathDestEqualsSourceMatchesExpectedUnion() {
    let accumulator = DirtyRegion32Accumulator(reserveCapacity: 8)

    accumulator.addRect(x: 0, y: 0, width: 10, height: 10)
    accumulator.addRect(x: 20, y: 0, width: 10, height: 10)
    accumulator.addRect(x: 5, y: 0, width: 20, height: 10)

    let snapshot = accumulator.snapshot()
    let expected = DirtyRect32(x1: 0, y1: 0, x2: 30, y2: 10)

    #expect(snapshot.rects == [expected])
    #expect(snapshot.extents == expected)
    #expect(accumulator._debugStateTag == .singleInline)
}

@Test
func lazyCacheMaterializationStaysConsistent() {
    let accumulator = DirtyRegion32Accumulator(reserveCapacity: 8)

    accumulator.addRect(x: -4, y: -4, width: 4, height: 4)
    #expect(accumulator.extents == DirtyRect32(x1: -4, y1: -4, x2: 0, y2: 0))

    let firstRead = accumulator.withRects { Array($0) }
    #expect(firstRead == [DirtyRect32(x1: -4, y1: -4, x2: 0, y2: 0)])

    accumulator.addRect(x: 10, y: 10, width: 5, height: 5)

    let secondRead = accumulator.withRects { Array($0) }
    #expect(secondRead.count == 2)
    #expect(secondRead[0] == DirtyRect32(x1: -4, y1: -4, x2: 0, y2: 0))
    #expect(secondRead[1] == DirtyRect32(x1: 10, y1: 10, x2: 15, y2: 15))

    #expect(accumulator.extents == DirtyRect32(x1: -4, y1: -4, x2: 15, y2: 15))

    let snapshot = accumulator.snapshot()
    #expect(snapshot.rects == secondRead)
    #expect(snapshot.extents == DirtyRect32(x1: -4, y1: -4, x2: 15, y2: 15))
}
