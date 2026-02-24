import Foundation
import PixmanKit

private struct WorkloadRect {
    let x: Int32
    let y: Int32
    let width: UInt32
    let height: UInt32
}

private struct WorkloadScenario {
    let name: String
    let frameCount: Int
    let rectsPerFrame: Int
    let rects: [WorkloadRect]
}

private enum BenchmarkMode: String {
    case quick
    case full

    var targetSeconds: Double {
        switch self {
        case .quick:
            0.30
        case .full:
            1.20
        }
    }
}

private enum WorkloadError: Error, CustomStringConvertible {
    case invalidFormat(String)

    var description: String {
        switch self {
        case let .invalidFormat(message):
            message
        }
    }
}

private enum WorkloadParser {
    static func parse(path: String) throws -> [WorkloadScenario] {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        let bytes = [UInt8](data)
        var offset = 0

        let magic = try readBytes(bytes, offset: &offset, count: 8)
        guard String(decoding: magic, as: UTF8.self) == "DRUWL001" else {
            throw WorkloadError.invalidFormat("Invalid workload magic. Expected DRUWL001")
        }

        let scenarioCount = try Int(readUInt32LE(bytes, offset: &offset))
        var scenarios: [WorkloadScenario] = []
        scenarios.reserveCapacity(scenarioCount)

        for _ in 0 ..< scenarioCount {
            let nameBytes = try readBytes(bytes, offset: &offset, count: 16)
            let name = decodeNullTerminatedASCII(nameBytes)
            let frameCount = try Int(readUInt32LE(bytes, offset: &offset))
            let rectsPerFrame = try Int(readUInt32LE(bytes, offset: &offset))

            guard frameCount > 0, rectsPerFrame > 0 else {
                throw WorkloadError.invalidFormat("Scenario \(name) has invalid dimensions")
            }

            let rectCount = frameCount * rectsPerFrame
            var rects: [WorkloadRect] = []
            rects.reserveCapacity(rectCount)

            for _ in 0 ..< rectCount {
                let x = try Int32(bitPattern: readUInt32LE(bytes, offset: &offset))
                let y = try Int32(bitPattern: readUInt32LE(bytes, offset: &offset))
                let width = try readUInt32LE(bytes, offset: &offset)
                let height = try readUInt32LE(bytes, offset: &offset)

                rects.append(WorkloadRect(x: x, y: y, width: width, height: height))
            }

            scenarios.append(
                WorkloadScenario(
                    name: name,
                    frameCount: frameCount,
                    rectsPerFrame: rectsPerFrame,
                    rects: rects
                )
            )
        }

        if offset != bytes.count {
            throw WorkloadError.invalidFormat("Trailing bytes found in workload: \(bytes.count - offset)")
        }

        return scenarios
    }

    private static func readBytes(_ bytes: [UInt8], offset: inout Int, count: Int) throws -> ArraySlice<UInt8> {
        guard count >= 0, offset + count <= bytes.count else {
            throw WorkloadError.invalidFormat("Unexpected end of workload file")
        }

        defer { offset += count }
        return bytes[offset ..< (offset + count)]
    }

    private static func readUInt32LE(_ bytes: [UInt8], offset: inout Int) throws -> UInt32 {
        let raw = try readBytes(bytes, offset: &offset, count: 4)
        let b0 = UInt32(raw[raw.startIndex])
        let b1 = UInt32(raw[raw.startIndex + 1]) << 8
        let b2 = UInt32(raw[raw.startIndex + 2]) << 16
        let b3 = UInt32(raw[raw.startIndex + 3]) << 24
        return b0 | b1 | b2 | b3
    }

    private static func decodeNullTerminatedASCII(_ bytes: ArraySlice<UInt8>) -> String {
        let trimmed = bytes.prefix { $0 != 0 }
        return String(decoding: trimmed, as: UTF8.self)
    }
}

private func nowSeconds() -> Double {
    Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000
}

private func runPass(
    scenario: WorkloadScenario,
    frameCount: Int,
    accumulator: DirtyRegion32Accumulator,
    collectOutput: Bool,
    checksum: inout UInt64
) {
    for frameIndex in 0 ..< frameCount {
        let base = frameIndex * scenario.rectsPerFrame
        accumulator.reset(keepingCapacity: true)

        for offset in 0 ..< scenario.rectsPerFrame {
            let rect = scenario.rects[base + offset]
            accumulator.addRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
        }

        if collectOutput {
            if let extents = accumulator.extents {
                checksum &+= UInt64(UInt32(bitPattern: extents.x1))
                checksum &+= UInt64(UInt32(bitPattern: extents.y1))
                checksum &+= UInt64(UInt32(bitPattern: extents.x2))
                checksum &+= UInt64(UInt32(bitPattern: extents.y2))
            }

            let count = accumulator.withRects { $0.count }
            checksum &+= UInt64(count)
        }
    }
}

private func measureScenario(
    _ scenario: WorkloadScenario,
    mode: BenchmarkMode,
    collectOutput: Bool
) -> (rectsPerSecond: Double, checksum: UInt64, frames: Int) {
    let framesToUse = mode == .quick ? min(128, scenario.frameCount) : scenario.frameCount
    let accumulator = DirtyRegion32Accumulator(reserveCapacity: scenario.rectsPerFrame)

    var checksum: UInt64 = 0
    runPass(
        scenario: scenario,
        frameCount: framesToUse,
        accumulator: accumulator,
        collectOutput: collectOutput,
        checksum: &checksum
    )

    var passes = 0
    var elapsedSeconds = 0.0
    let startWall = nowSeconds()

    while elapsedSeconds < mode.targetSeconds {
        runPass(
            scenario: scenario,
            frameCount: framesToUse,
            accumulator: accumulator,
            collectOutput: collectOutput,
            checksum: &checksum
        )
        passes += 1
        elapsedSeconds = nowSeconds() - startWall
    }

    let processedRects = UInt64(passes) * UInt64(framesToUse) * UInt64(scenario.rectsPerFrame)
    let rectsPerSecond = processedRects > 0 && elapsedSeconds > 0
        ? Double(processedRects) / elapsedSeconds
        : 0.0

    return (rectsPerSecond: rectsPerSecond, checksum: checksum, frames: framesToUse)
}

private func runScenario(_ scenario: WorkloadScenario, mode: BenchmarkMode, diagnostic: Bool) {
    let full = measureScenario(scenario, mode: mode, collectOutput: true)
    let formattedRectsPerSecond = String(format: "%.3f", full.rectsPerSecond)
    print("RESULT scenario=\(scenario.name) rects_per_sec=\(formattedRectsPerSecond) frames=\(full.frames) rects_per_frame=\(scenario.rectsPerFrame) checksum=\(full.checksum)")

    if diagnostic {
        let coreOnly = measureScenario(scenario, mode: mode, collectOutput: false)
        let formattedCore = String(format: "%.3f", coreOnly.rectsPerSecond)
        let outputOverhead = coreOnly.rectsPerSecond > 0
            ? (1.0 - (full.rectsPerSecond / coreOnly.rectsPerSecond))
            : 0.0
        let formattedOverhead = String(format: "%.4f", outputOverhead)
        print("DIAG scenario=\(scenario.name) core_rects_per_sec=\(formattedCore) output_overhead_ratio=\(formattedOverhead)")
    }
}

private struct ParsedArguments {
    let workloadPath: String
    let mode: BenchmarkMode
    let diagnostic: Bool
}

private func parseArguments() throws -> ParsedArguments {
    var workloadPath = "Benchmarks/workloads/dirty_union_v1.bin"
    var mode: BenchmarkMode = .quick
    var diagnostic = false

    var index = 1
    let arguments = CommandLine.arguments
    while index < arguments.count {
        let argument = arguments[index]
        switch argument {
        case "--workload":
            index += 1
            guard index < arguments.count else {
                throw WorkloadError.invalidFormat("Missing value for --workload")
            }
            workloadPath = arguments[index]
        case "--mode":
            index += 1
            guard index < arguments.count, let parsed = BenchmarkMode(rawValue: arguments[index]) else {
                throw WorkloadError.invalidFormat("Invalid value for --mode. Use quick or full")
            }
            mode = parsed
        case "--diagnostic":
            diagnostic = true
        case "--help", "-h":
            print("Usage: PixmanKitDirtyUnionBench [--workload <path>] [--mode quick|full] [--diagnostic]")
            exit(0)
        default:
            throw WorkloadError.invalidFormat("Unknown argument: \(argument)")
        }
        index += 1
    }

    return ParsedArguments(workloadPath: workloadPath, mode: mode, diagnostic: diagnostic)
}

do {
    let arguments = try parseArguments()
    let scenarios = try WorkloadParser.parse(path: arguments.workloadPath)

    for scenario in scenarios {
        runScenario(scenario, mode: arguments.mode, diagnostic: arguments.diagnostic)
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
