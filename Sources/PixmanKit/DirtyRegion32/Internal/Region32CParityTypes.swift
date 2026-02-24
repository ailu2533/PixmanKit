struct CRectsView {
    let base: UnsafePointer<CBox32>
    let count: Int

    @inline(__always)
    subscript(index: Int) -> CBox32 {
        return base[index]
    }
}

private nonisolated(unsafe) let cEmptyRectsSentinel: UnsafePointer<CBox32> = {
    let pointer = UnsafeMutablePointer<CBox32>.allocate(capacity: 1)
    pointer.initialize(to: .empty)
    return UnsafePointer(pointer)
}()

struct CBox32: Sendable, Equatable, Codable {
    var x1: Int32
    var y1: Int32
    var x2: Int32
    var y2: Int32

    static let empty = CBox32(x1: 0, y1: 0, x2: 0, y2: 0)

    @inline(__always)
    var isGoodRect: Bool {
        x1 < x2 && y1 < y2
    }

    @inline(__always)
    var isBadRect: Bool {
        x1 > x2 || y1 > y2
    }

    @inline(__always)
    static func extentCheck(_ lhs: CBox32, _ rhs: CBox32) -> Bool {
        !(
            lhs.x2 <= rhs.x1 ||
                lhs.x1 >= rhs.x2 ||
                lhs.y2 <= rhs.y1 ||
                lhs.y1 >= rhs.y2
        )
    }

    @inline(__always)
    static func subsumes(_ lhs: CBox32, _ rhs: CBox32) -> Bool {
        lhs.x1 <= rhs.x1 && lhs.x2 >= rhs.x2 && lhs.y1 <= rhs.y1 && lhs.y2 >= rhs.y2
    }

    @inline(__always)
    static func cCompatibleAdd(_ lhs: Int32, _ rhs: UInt32) -> Int32 {
        Int32(bitPattern: UInt32(bitPattern: lhs) &+ rhs)
    }
}

enum CRegion32StateTag: String, Sendable, Codable {
    case singleInline
    case emptyData
    case heapData
    case brokenData
}

final class CRegionHeapData: @unchecked Sendable {
    private var baseAddress: UnsafeMutablePointer<CBox32>
    private var allocatedCount: Int
    private(set) var size: Int
    var numRects: Int

    init?(size: Int, numRects: Int = 0) {
        guard size >= 0 else {
            return nil
        }

        let allocated = max(size, 1)
        baseAddress = UnsafeMutablePointer<CBox32>.allocate(capacity: allocated)
        baseAddress.initialize(repeating: .empty, count: allocated)
        allocatedCount = allocated
        self.size = size
        self.numRects = min(max(numRects, 0), size)
    }

    deinit {
        baseAddress.deinitialize(count: allocatedCount)
        baseAddress.deallocate()
    }

    @inline(__always)
    subscript(index: Int) -> CBox32 {
        get {
            baseAddress[index]
        }
        set {
            baseAddress[index] = newValue
        }
    }

    @inline(__always)
    var mutableBaseAddress: UnsafeMutablePointer<CBox32> {
        baseAddress
    }

    func reallocate(to newSize: Int) -> Bool {
        guard newSize >= 0 else {
            return false
        }

        if newSize == size {
            return true
        }

        let allocated = max(newSize, 1)
        let pointer = UnsafeMutablePointer<CBox32>.allocate(capacity: allocated)
        pointer.initialize(repeating: .empty, count: allocated)

        let copyCount = min(size, newSize)
        if copyCount > 0 {
            for index in 0 ..< copyCount {
                pointer[index] = baseAddress[index]
            }
        }

        baseAddress.deinitialize(count: allocatedCount)
        baseAddress.deallocate()

        baseAddress = pointer
        allocatedCount = allocated
        size = newSize
        if numRects > newSize {
            numRects = newSize
        }

        return true
    }

    func clone(trimTo newSize: Int, rectCount: Int) -> CRegionHeapData? {
        guard let copy = CRegionHeapData(size: newSize, numRects: 0) else {
            return nil
        }

        let limit = min(min(rectCount, numRects), newSize)
        if limit > 0 {
            for index in 0 ..< limit {
                copy[index] = baseAddress[index]
            }
        }
        copy.numRects = limit

        return copy
    }

    @inline(__always)
    func rectsView() -> CRectsView {
        let count = min(numRects, size)
        return CRectsView(base: UnsafePointer(baseAddress), count: count)
    }
}

enum CRegionDataState: Sendable {
    case singleInline
    case emptyData
    case heapData(CRegionHeapData)
    case brokenData

    var tag: CRegion32StateTag {
        switch self {
        case .singleInline:
            .singleInline
        case .emptyData:
            .emptyData
        case .heapData:
            .heapData
        case .brokenData:
            .brokenData
        }
    }
}

struct CRegion32: Sendable {
    var extents: CBox32
    var dataState: CRegionDataState

    init(extents: CBox32 = .empty, dataState: CRegionDataState = .emptyData) {
        self.extents = extents
        self.dataState = dataState
    }

    static func empty() -> CRegion32 {
        CRegion32(extents: .empty, dataState: .emptyData)
    }

    static func single(_ box: CBox32) -> CRegion32 {
        CRegion32(extents: box, dataState: .singleInline)
    }

    var stateTag: CRegion32StateTag {
        dataState.tag
    }

    var heapData: CRegionHeapData? {
        if case let .heapData(heap) = dataState {
            return heap
        }
        return nil
    }

    @inline(__always)
    func isNar() -> Bool {
        if case .brokenData = dataState {
            return true
        }
        return false
    }

    @inline(__always)
    func isNil() -> Bool {
        switch dataState {
        case .singleInline:
            false
        case .emptyData:
            true
        case let .heapData(payload):
            payload.numRects == 0
        case .brokenData:
            true
        }
    }

    @inline(__always)
    func numRects() -> Int {
        switch dataState {
        case .singleInline:
            1
        case .emptyData:
            0
        case let .heapData(payload):
            payload.numRects
        case .brokenData:
            0
        }
    }

    @inline(__always)
    func size() -> Int {
        switch dataState {
        case let .heapData(payload):
            payload.size
        case .singleInline, .emptyData, .brokenData:
            0
        }
    }

    func withRectsView<R>(_ body: (CRectsView) throws -> R) rethrows -> R {
        switch dataState {
        case .singleInline:
            return try withUnsafePointer(to: extents) { pointer in
                try body(CRectsView(base: pointer, count: 1))
            }
        case let .heapData(payload):
            return try body(payload.rectsView())
        case .emptyData, .brokenData:
            return try body(CRectsView(base: cEmptyRectsSentinel, count: 0))
        }
    }

    func rectsSnapshot() -> ContiguousArray<CBox32> {
        var rects: ContiguousArray<CBox32> = []
        rects.reserveCapacity(max(0, numRects()))
        withRectsView { view in
            if view.count == 0 {
                return
            }
            for index in 0 ..< view.count {
                rects.append(view[index])
            }
        }
        return rects
    }

    func dirtyExtents() -> DirtyRect32? {
        guard numRects() > 0 else {
            return nil
        }

        return DirtyRect32(x1: extents.x1, y1: extents.y1, x2: extents.x2, y2: extents.y2)
    }

    func dirtyRects() -> [DirtyRect32] {
        var result: [DirtyRect32] = []
        result.reserveCapacity(max(0, numRects()))
        withRectsView { view in
            if view.count == 0 {
                return
            }
            for index in 0 ..< view.count {
                let box = view[index]
                result.append(DirtyRect32(x1: box.x1, y1: box.y1, x2: box.x2, y2: box.y2))
            }
        }
        return result
    }
}
