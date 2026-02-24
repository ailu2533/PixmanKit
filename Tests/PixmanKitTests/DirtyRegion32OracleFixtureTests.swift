import Foundation
@testable import PixmanKit
import Testing

private struct OracleFixture: Codable {
    let version: Int
    let cases: [OracleCase]
}

private struct OracleCase: Codable {
    let name: String
    let inputs: [OracleInputRect]
    let output: OracleOutput
}

private struct OracleInputRect: Codable {
    let x: Int32
    let y: Int32
    let width: UInt32
    let height: UInt32
}

private struct OracleOutput: Codable {
    let extents: OracleRect?
    let rects: [OracleRect]
}

private struct OracleRect: Codable {
    let x1: Int32
    let y1: Int32
    let x2: Int32
    let y2: Int32

    var asDirtyRect: DirtyRect32 {
        DirtyRect32(x1: x1, y1: y1, x2: x2, y2: y2)
    }
}

@Test
func oracleFixtureMatchesPixmanBehavior() throws {
    let fixtureURL = try #require(Bundle.module.url(forResource: "dirty_union_oracle_v1", withExtension: "json"))
    let data = try Data(contentsOf: fixtureURL)
    let fixture = try JSONDecoder().decode(OracleFixture.self, from: data)

    #expect(fixture.version == 1)
    #expect(!fixture.cases.isEmpty)

    for testCase in fixture.cases {
        let accumulator = DirtyRegion32Accumulator(reserveCapacity: testCase.inputs.count)

        for input in testCase.inputs {
            accumulator.addRect(x: input.x, y: input.y, width: input.width, height: input.height)
        }

        let snapshot = accumulator.snapshot()
        let expectedRects = testCase.output.rects.map(\.asDirtyRect)
        let expectedExtents = testCase.output.extents?.asDirtyRect

        #expect(snapshot.rects == expectedRects, "Mismatch in \(testCase.name) rect list")
        #expect(snapshot.extents == expectedExtents, "Mismatch in \(testCase.name) extents")
    }
}
