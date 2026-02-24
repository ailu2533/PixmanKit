@testable import PixmanKit
import Testing

@Test
func emptyAccumulatorIsEmpty() {
    let accumulator = DirtyRegion32Accumulator()

    #expect(accumulator.extents == nil)

    let snapshot = accumulator.snapshot()
    #expect(snapshot.extents == nil)
    #expect(snapshot.rects.isEmpty)
}

@Test
func singleRectRoundTrips() {
    let accumulator = DirtyRegion32Accumulator()
    accumulator.addRect(x: 12, y: -3, width: 20, height: 10)

    let snapshot = accumulator.snapshot()
    #expect(snapshot.extents == DirtyRect32(x1: 12, y1: -3, x2: 32, y2: 7))
    #expect(snapshot.rects == [DirtyRect32(x1: 12, y1: -3, x2: 32, y2: 7)])
}

@Test
func overlapAndTouchingRectsMergeInBand() {
    let accumulator = DirtyRegion32Accumulator()
    accumulator.addRect(x: 0, y: 0, width: 10, height: 10)
    accumulator.addRect(x: 5, y: 0, width: 5, height: 10)
    accumulator.addRect(x: 10, y: 0, width: 4, height: 10)

    let snapshot = accumulator.snapshot()
    #expect(snapshot.rects == [DirtyRect32(x1: 0, y1: 0, x2: 14, y2: 10)])
    #expect(snapshot.extents == DirtyRect32(x1: 0, y1: 0, x2: 14, y2: 10))
}

@Test
func verticallyAdjacentBandsCoalesce() {
    let accumulator = DirtyRegion32Accumulator()
    accumulator.addRect(x: -5, y: 0, width: 10, height: 5)
    accumulator.addRect(x: -5, y: 5, width: 10, height: 5)

    let snapshot = accumulator.snapshot()
    #expect(snapshot.rects == [DirtyRect32(x1: -5, y1: 0, x2: 5, y2: 10)])
    #expect(snapshot.extents == DirtyRect32(x1: -5, y1: 0, x2: 5, y2: 10))
}

@Test
func supportsNegativeCoordinates() {
    let accumulator = DirtyRegion32Accumulator()
    accumulator.addRect(x: -100, y: -50, width: 30, height: 40)
    accumulator.addRect(x: -90, y: -20, width: 50, height: 10)

    let snapshot = accumulator.snapshot()

    #expect(snapshot.extents == DirtyRect32(x1: -100, y1: -50, x2: -40, y2: -10))
    #expect(snapshot.rects.count == 2)
    #expect(snapshot.rects[0] == DirtyRect32(x1: -100, y1: -50, x2: -70, y2: -20))
    #expect(snapshot.rects[1] == DirtyRect32(x1: -100, y1: -20, x2: -40, y2: -10))
}

@Test
func zeroAreaInputsAreIgnored() {
    let accumulator = DirtyRegion32Accumulator()

    accumulator.addRect(x: 10, y: 10, width: 0, height: 10)
    accumulator.addRect(x: 10, y: 10, width: 10, height: 0)
    accumulator.addRect(DirtyRect32(x1: 5, y1: 5, x2: 5, y2: 7))

    let snapshot = accumulator.snapshot()
    #expect(snapshot.extents == nil)
    #expect(snapshot.rects.isEmpty)
}

@Test
func addRectsUnsafeBufferPointerPath() {
    let accumulator = DirtyRegion32Accumulator()
    let rects = [
        DirtyRect32(x1: 0, y1: 0, x2: 10, y2: 10),
        DirtyRect32(x1: 10, y1: 0, x2: 20, y2: 10),
        DirtyRect32(x1: 2, y1: 2, x2: 4, y2: 4),
    ]

    rects.withUnsafeBufferPointer { buffer in
        accumulator.addRects(buffer)
    }

    let snapshot = accumulator.snapshot()
    #expect(snapshot.rects == [DirtyRect32(x1: 0, y1: 0, x2: 20, y2: 10)])
    #expect(snapshot.extents == DirtyRect32(x1: 0, y1: 0, x2: 20, y2: 10))
}

@Test
func extentsMatchesRectsUnion() {
    let accumulator = DirtyRegion32Accumulator()
    accumulator.addRect(x: 30, y: 40, width: 6, height: 3)
    accumulator.addRect(x: -10, y: 3, width: 4, height: 4)
    accumulator.addRect(x: 0, y: 0, width: 1, height: 1)

    let snapshot = accumulator.snapshot()
    #expect(snapshot.extents == union(of: snapshot.rects))
}

private func union(of rects: [DirtyRect32]) -> DirtyRect32? {
    guard var current = rects.first else {
        return nil
    }

    for rect in rects.dropFirst() {
        current = current.unioned(with: rect)
    }

    return current
}
