import Foundation
@testable import PixmanKit
import Testing

private struct StepOracleFixture: Codable {
    let version: Int
    let cases: [StepOracleCase]
}

private struct StepOracleCase: Codable {
    let name: String
    let steps: [StepOracleStep]
}

private struct StepOracleStep: Codable {
    let input: StepOracleInput
    let output: StepOracleOutput
}

private struct StepOracleInput: Codable {
    let x: Int32
    let y: Int32
    let width: UInt32
    let height: UInt32
}

private struct StepOracleOutput: Codable {
    let state: String
    let extents: StepOracleRect?
    let rects: [StepOracleRect]
}

private struct StepOracleRect: Codable {
    let x1: Int32
    let y1: Int32
    let x2: Int32
    let y2: Int32

    var dirty: DirtyRect32 {
        DirtyRect32(x1: x1, y1: y1, x2: x2, y2: y2)
    }
}

@Test
func stepByStepParityMatchesCOracle() throws {
    let environment = ProcessInfo.processInfo.environment
    let data: Data

    if let overridePath = environment["DIRTY_UNION_STEP_FIXTURE_PATH"], !overridePath.isEmpty {
        data = try Data(contentsOf: URL(fileURLWithPath: overridePath))
    } else {
        let fixtureURL = try #require(Bundle.module.url(forResource: "dirty_union_step_oracle_v1", withExtension: "json"))
        data = try Data(contentsOf: fixtureURL)
    }

    let fixture = try JSONDecoder().decode(StepOracleFixture.self, from: data)

    #expect(fixture.version == 1)
    #expect(!fixture.cases.isEmpty)

    for testCase in fixture.cases {
        let accumulator = DirtyRegion32Accumulator(reserveCapacity: 128)

        for (stepIndex, step) in testCase.steps.enumerated() {
            accumulator.addRect(x: step.input.x, y: step.input.y, width: step.input.width, height: step.input.height)

            let snapshot = accumulator.snapshot()
            let expectedRects = step.output.rects.map(\.dirty)
            let expectedExtents = step.output.extents?.dirty

            #expect(snapshot.rects == expectedRects, "rect mismatch in \(testCase.name) step \(stepIndex)")
            #expect(snapshot.extents == expectedExtents, "extents mismatch in \(testCase.name) step \(stepIndex)")
            #expect(accumulator._debugStateTag.rawValue == step.output.state, "state mismatch in \(testCase.name) step \(stepIndex)")
            #expect(accumulator._debugRectCount == expectedRects.count, "rect count mismatch in \(testCase.name) step \(stepIndex)")
        }
    }
}
