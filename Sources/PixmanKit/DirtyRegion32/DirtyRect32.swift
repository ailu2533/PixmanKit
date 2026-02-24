public struct DirtyRect32: Sendable, Equatable, Hashable {
    public var x1: Int32
    public var y1: Int32
    public var x2: Int32
    public var y2: Int32

    public init(x1: Int32, y1: Int32, x2: Int32, y2: Int32) {
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
    }

    public static func fromXYWH(x: Int32, y: Int32, width: UInt32, height: UInt32) -> DirtyRect32? {
        guard width > 0, height > 0 else {
            return nil
        }

        let x2 = Int64(x) + Int64(width)
        let y2 = Int64(y) + Int64(height)

        guard x2 <= Int64(Int32.max), y2 <= Int64(Int32.max) else {
            return nil
        }

        return DirtyRect32(x1: x, y1: y, x2: Int32(x2), y2: Int32(y2))
    }

    @inlinable
    var isValid: Bool {
        x1 < x2 && y1 < y2
    }

    @inlinable
    func unioned(with other: DirtyRect32) -> DirtyRect32 {
        DirtyRect32(
            x1: min(x1, other.x1),
            y1: min(y1, other.y1),
            x2: max(x2, other.x2),
            y2: max(y2, other.y2)
        )
    }
}
