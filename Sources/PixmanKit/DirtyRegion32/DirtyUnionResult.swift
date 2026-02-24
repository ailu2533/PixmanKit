public struct DirtyUnionResult: Sendable, Equatable {
    public let extents: DirtyRect32?
    public let rects: [DirtyRect32]

    public init(extents: DirtyRect32?, rects: [DirtyRect32]) {
        self.extents = extents
        self.rects = rects
    }
}
