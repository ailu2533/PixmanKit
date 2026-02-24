struct Region32Storage {
    private var region: CRegion32
    private var cachedRects: ContiguousArray<DirtyRect32>
    private var cachedExtents: DirtyRect32?
    private var cacheDirty: Bool

    init(reserveCapacity: Int) {
        region = .empty()
        cachedRects = []
        cachedExtents = nil
        cacheDirty = false
        cachedRects.reserveCapacity(max(0, reserveCapacity))
    }

    mutating func reset(keepingCapacity: Bool) {
        region = .empty()

        if keepingCapacity {
            cachedRects.removeAll(keepingCapacity: true)
        } else {
            cachedRects = []
        }
        cachedExtents = nil
        cacheDirty = false
    }

    mutating func addRect(x: Int32, y: Int32, width: UInt32, height: UInt32) {
        _ = Region32CParityCore.unionRectInPlace(&region, x: x, y: y, width: width, height: height)
        cacheDirty = true
    }

    mutating func addRect(_ rect: DirtyRect32) {
        guard rect.isValid else {
            return
        }

        let box = CBox32(x1: rect.x1, y1: rect.y1, x2: rect.x2, y2: rect.y2)
        _ = Region32CParityCore.unionBoxInPlace(&region, box: box)
        cacheDirty = true
    }

    mutating func withRects<R>(
        _ body: (UnsafeBufferPointer<DirtyRect32>) throws -> R
    ) rethrows -> R {
        materializeCacheIfNeeded()
        return try cachedRects.withUnsafeBufferPointer(body)
    }

    mutating func snapshot() -> DirtyUnionResult {
        materializeCacheIfNeeded()
        return DirtyUnionResult(extents: cachedExtents, rects: Array(cachedRects))
    }

    mutating func extents() -> DirtyRect32? {
        materializeCacheIfNeeded()
        return cachedExtents
    }

    private mutating func materializeCacheIfNeeded() {
        if !cacheDirty {
            return
        }

        cachedExtents = region.dirtyExtents()
        cachedRects.removeAll(keepingCapacity: true)

        region.withRectsView { rects in
            if rects.count > cachedRects.capacity {
                cachedRects.reserveCapacity(rects.count)
            }
            for index in 0 ..< rects.count {
                let box = rects[index]
                cachedRects.append(
                    DirtyRect32(
                        x1: box.x1,
                        y1: box.y1,
                        x2: box.x2,
                        y2: box.y2
                    )
                )
            }
        }

        cacheDirty = false
    }

    var debugStateTag: CRegion32StateTag {
        region.stateTag
    }

    var debugRectCount: Int {
        region.numRects()
    }

    mutating func debugForceBroken() {
        _ = Region32CParityCore.breakRegion(&region)
        cacheDirty = true
    }
}
