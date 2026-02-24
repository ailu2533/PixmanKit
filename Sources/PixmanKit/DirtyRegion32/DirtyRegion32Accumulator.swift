/// `DirtyRegion32Accumulator` is intentionally non-thread-safe.
/// It is designed for single-threaded UI/render loops.
public final class DirtyRegion32Accumulator {
    private var storage: Region32Storage

    public init(reserveCapacity: Int = 128) {
        storage = Region32Storage(reserveCapacity: reserveCapacity)
    }

    public func reset(keepingCapacity: Bool = true) {
        storage.reset(keepingCapacity: keepingCapacity)
    }

    public func addRect(x: Int32, y: Int32, width: UInt32, height: UInt32) {
        storage.addRect(x: x, y: y, width: width, height: height)
    }

    public func addRect(_ rect: DirtyRect32) {
        storage.addRect(rect)
    }

    public func addRects(_ rects: UnsafeBufferPointer<DirtyRect32>) {
        for rect in rects {
            storage.addRect(rect)
        }
    }

    public var extents: DirtyRect32? {
        storage.extents()
    }

    public func withRects<R>(
        _ body: (UnsafeBufferPointer<DirtyRect32>) throws -> R
    ) rethrows -> R {
        try storage.withRects(body)
    }

    public func snapshot() -> DirtyUnionResult {
        storage.snapshot()
    }

    var _debugStateTag: CRegion32StateTag {
        storage.debugStateTag
    }

    var _debugRectCount: Int {
        storage.debugRectCount
    }

    func _debugForceBrokenState() {
        storage.debugForceBroken()
    }
}
