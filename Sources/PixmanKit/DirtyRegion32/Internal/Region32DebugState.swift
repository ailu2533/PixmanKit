enum CRegion32StateTag: String, Sendable, Codable {
    case singleInline
    case emptyData
    case heapData
    case brokenData
}
