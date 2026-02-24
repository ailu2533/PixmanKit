@testable import PixmanKit
import Testing

private struct DeterministicRNG {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func nextUInt32() -> UInt32 {
        state = state &* 2_862_933_555_777_941_757 &+ 3_037_000_493
        return UInt32(truncatingIfNeeded: state >> 16)
    }

    mutating func nextInt32(in range: ClosedRange<Int32>) -> Int32 {
        let span = UInt32(bitPattern: range.upperBound &- range.lowerBound) &+ 1
        let value = nextUInt32() % span
        return range.lowerBound &+ Int32(bitPattern: value)
    }

    mutating func nextUInt32(in range: ClosedRange<UInt32>) -> UInt32 {
        let span = range.upperBound &- range.lowerBound &+ 1
        return range.lowerBound &+ (nextUInt32() % span)
    }
}

@Test
func randomWorkloadsPreserveCanonicalInvariants() {
    var rng = DeterministicRNG(seed: 0x1234_5678)

    for _ in 0 ..< 60 {
        let accumulator = DirtyRegion32Accumulator(reserveCapacity: 256)
        let rectCount = Int(rng.nextUInt32(in: 16 ... 220))

        for _ in 0 ..< rectCount {
            let x = rng.nextInt32(in: -1024 ... 1024)
            let y = rng.nextInt32(in: -1024 ... 1024)
            let width = rng.nextUInt32(in: 0 ... 96)
            let height = rng.nextUInt32(in: 0 ... 96)
            accumulator.addRect(x: x, y: y, width: width, height: height)
        }

        let snapshot = accumulator.snapshot()
        assertCanonical(snapshot.rects)
        #expect(snapshot.extents == union(of: snapshot.rects))
    }
}

private func assertCanonical(_ rects: [DirtyRect32]) {
    for rect in rects {
        #expect(rect.x1 < rect.x2)
        #expect(rect.y1 < rect.y2)
    }

    for index in 1 ..< rects.count {
        let previous = rects[index - 1]
        let current = rects[index]

        if previous.y1 == current.y1 {
            #expect(previous.y2 == current.y2)
            #expect(previous.x2 < current.x1)
        } else {
            #expect(previous.y1 < current.y1)
        }
    }

    for leftIndex in 0 ..< rects.count {
        for rightIndex in (leftIndex + 1) ..< rects.count {
            #expect(!overlaps(rects[leftIndex], rects[rightIndex]))
        }
    }

    let bands = extractBands(rects)
    for bandIndex in 1 ..< bands.count {
        let previous = bands[bandIndex - 1]
        let current = bands[bandIndex]
        if previous.y2 == current.y1 {
            #expect(previous.intervals != current.intervals)
        }
    }
}

private struct BandIntervals: Equatable {
    struct Segment: Equatable {
        let x1: Int32
        let x2: Int32
    }

    let y1: Int32
    let y2: Int32
    let intervals: [Segment]

    static func == (lhs: BandIntervals, rhs: BandIntervals) -> Bool {
        lhs.y1 == rhs.y1 && lhs.y2 == rhs.y2 && lhs.intervals.elementsEqual(rhs.intervals, by: ==)
    }
}

private func extractBands(_ rects: [DirtyRect32]) -> [BandIntervals] {
    var bands: [BandIntervals] = []
    bands.reserveCapacity(rects.count)

    var currentY1: Int32?
    var currentY2: Int32 = 0
    var intervals: [BandIntervals.Segment] = []

    for rect in rects {
        if currentY1 == nil {
            currentY1 = rect.y1
            currentY2 = rect.y2
            intervals = [.init(x1: rect.x1, x2: rect.x2)]
            continue
        }

        if rect.y1 == currentY1, rect.y2 == currentY2 {
            intervals.append(.init(x1: rect.x1, x2: rect.x2))
            continue
        }

        bands.append(BandIntervals(y1: currentY1!, y2: currentY2, intervals: intervals))
        currentY1 = rect.y1
        currentY2 = rect.y2
        intervals = [.init(x1: rect.x1, x2: rect.x2)]
    }

    if let y1 = currentY1 {
        bands.append(BandIntervals(y1: y1, y2: currentY2, intervals: intervals))
    }

    return bands
}

private func overlaps(_ a: DirtyRect32, _ b: DirtyRect32) -> Bool {
    !(a.x2 <= b.x1 || a.x1 >= b.x2 || a.y2 <= b.y1 || a.y1 >= b.y2)
}

private func union(of rects: [DirtyRect32]) -> DirtyRect32? {
    guard var result = rects.first else {
        return nil
    }

    for rect in rects.dropFirst() {
        result = result.unioned(with: rect)
    }

    return result
}
