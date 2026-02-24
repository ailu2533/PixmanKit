import CPixmanDirtyBridge

private final class Region32Handle {
    let raw: OpaquePointer

    init?() {
        guard let handle = pk_dirty_region32_create() else {
            return nil
        }
        raw = handle
    }

    deinit {
        pk_dirty_region32_destroy(raw)
    }
}

struct Region32Storage {
    private var region: Region32Handle
    private var cachedRects: ContiguousArray<DirtyRect32>
    private var cachedExtents: DirtyRect32?
    private var cacheDirty: Bool

    init(reserveCapacity: Int) {
        guard let handle = Region32Handle() else {
            fatalError("Failed to allocate pixman region handle")
        }

        region = handle
        cachedRects = []
        cachedExtents = nil
        cacheDirty = false
        cachedRects.reserveCapacity(max(0, reserveCapacity))
    }

    mutating func reset(keepingCapacity: Bool) {
        pk_dirty_region32_reset(region.raw)

        if keepingCapacity {
            cachedRects.removeAll(keepingCapacity: true)
        } else {
            cachedRects = []
        }
        cachedExtents = nil
        cacheDirty = false
    }

    mutating func addRect(x: Int32, y: Int32, width: UInt32, height: UInt32) {
        _ = pk_dirty_region32_add_rect(region.raw, x, y, width, height)
        cacheDirty = true
    }

    mutating func addRect(_ rect: DirtyRect32) {
        guard rect.isValid else {
            return
        }

        let box = pk_box32_t(x1: rect.x1, y1: rect.y1, x2: rect.x2, y2: rect.y2)
        _ = pk_dirty_region32_add_box(region.raw, box)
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

        cachedRects.removeAll(keepingCapacity: true)

        let count = Int(pk_dirty_region32_rect_count(region.raw))

        if count > 0 {
            if count > cachedRects.capacity {
                cachedRects.reserveCapacity(count)
            }

            if let rawRects = pk_dirty_region32_rectangles(region.raw) {
                let rects = UnsafeBufferPointer(start: UnsafePointer<pk_box32_t>(rawRects), count: count)
                for box in rects {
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
        }

        var extentsBox = pk_box32_t(x1: 0, y1: 0, x2: 0, y2: 0)
        if pk_dirty_region32_extents(region.raw, &extentsBox) {
            cachedExtents = DirtyRect32(
                x1: extentsBox.x1,
                y1: extentsBox.y1,
                x2: extentsBox.x2,
                y2: extentsBox.y2
            )
        } else {
            cachedExtents = nil
        }

        cacheDirty = false
    }

    var debugStateTag: CRegion32StateTag {
        switch pk_dirty_region32_state_tag(region.raw) {
        case PK_REGION_STATE_SINGLE_INLINE:
            .singleInline
        case PK_REGION_STATE_EMPTY_DATA:
            .emptyData
        case PK_REGION_STATE_HEAP_DATA:
            .heapData
        case PK_REGION_STATE_BROKEN_DATA:
            .brokenData
        default:
            .emptyData
        }
    }

    var debugRectCount: Int {
        Int(pk_dirty_region32_rect_count(region.raw))
    }

    mutating func debugForceBroken() {
        pk_dirty_region32_force_broken(region.raw)
        cacheDirty = true
    }
}
