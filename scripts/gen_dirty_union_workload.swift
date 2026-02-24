#!/usr/bin/env swift

import Foundation

private struct ScenarioConfig {
    let name: String
    let rectsPerFrame: Int
}

private struct LCG {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func nextUInt32() -> UInt32 {
        state = state &* 6_364_136_223_846_793_005 &+ 1
        return UInt32(truncatingIfNeeded: state >> 16)
    }

    mutating func nextInt(in range: ClosedRange<Int32>) -> Int32 {
        let span = UInt32(bitPattern: range.upperBound &- range.lowerBound) &+ 1
        let value = nextUInt32() % span
        return range.lowerBound &+ Int32(bitPattern: value)
    }

    mutating func nextInt(in range: Range<Int32>) -> Int32 {
        let span = UInt32(bitPattern: range.upperBound &- range.lowerBound)
        let value = nextUInt32() % span
        return range.lowerBound &+ Int32(bitPattern: value)
    }
}

private func appendUInt32LE(_ value: UInt32, to data: inout Data) {
    var littleEndian = value.littleEndian
    withUnsafeBytes(of: &littleEndian) { rawBuffer in
        data.append(contentsOf: rawBuffer)
    }
}

private func appendInt32LE(_ value: Int32, to data: inout Data) {
    appendUInt32LE(UInt32(bitPattern: value), to: &data)
}

private func appendFixedASCII(_ value: String, width: Int, to data: inout Data) {
    var bytes = Array(value.utf8.prefix(width))
    if bytes.count < width {
        bytes.append(contentsOf: repeatElement(0, count: width - bytes.count))
    }
    data.append(contentsOf: bytes)
}

private func parseArguments() -> (output: String, frames: Int, seed: UInt64) {
    var output = "Benchmarks/workloads/dirty_union_v1.bin"
    var frames = 512
    var seed: UInt64 = 0x5EED_CAFE

    let arguments = CommandLine.arguments
    var index = 1
    while index < arguments.count {
        let argument = arguments[index]
        switch argument {
        case "--output":
            index += 1
            if index < arguments.count {
                output = arguments[index]
            }
        case "--frames":
            index += 1
            if index < arguments.count, let parsed = Int(arguments[index]), parsed > 0 {
                frames = parsed
            }
        case "--seed":
            index += 1
            if index < arguments.count, let parsed = UInt64(arguments[index]) {
                seed = parsed
            }
        case "--help", "-h":
            print("Usage: swift scripts/gen_dirty_union_workload.swift [--output <path>] [--frames <n>] [--seed <u64>]")
            exit(0)
        default:
            fputs("Unknown argument: \(argument)\n", stderr)
            exit(1)
        }
        index += 1
    }

    return (output, frames, seed)
}

private func generateWorkloadData(frames: Int, seed: UInt64) -> Data {
    let scenarios = [
        ScenarioConfig(name: "S1", rectsPerFrame: 64),
        ScenarioConfig(name: "S2", rectsPerFrame: 128),
        ScenarioConfig(name: "S3", rectsPerFrame: 256),
    ]

    let viewport: Int32 = 2048
    let clusterCount = 5

    var data = Data(capacity: 1024)
    data.append(contentsOf: Array("DRUWL001".utf8))
    appendUInt32LE(UInt32(scenarios.count), to: &data)

    var rng = LCG(seed: seed)

    for scenario in scenarios {
        appendFixedASCII(scenario.name, width: 16, to: &data)
        appendUInt32LE(UInt32(frames), to: &data)
        appendUInt32LE(UInt32(scenario.rectsPerFrame), to: &data)

        var centers: [(Int32, Int32)] = []
        centers.reserveCapacity(clusterCount)
        for _ in 0 ..< clusterCount {
            centers.append((
                rng.nextInt(in: (-viewport / 2) ... (viewport / 2)),
                rng.nextInt(in: (-viewport / 2) ... (viewport / 2))
            ))
        }

        for _ in 0 ..< frames {
            for centerIndex in 0 ..< clusterCount {
                let jitterX = rng.nextInt(in: -36 ... 36)
                let jitterY = rng.nextInt(in: -36 ... 36)
                var center = centers[centerIndex]
                center.0 &+= jitterX
                center.1 &+= jitterY

                if center.0 < -viewport { center.0 = -viewport }
                if center.0 > viewport { center.0 = viewport }
                if center.1 < -viewport { center.1 = -viewport }
                if center.1 > viewport { center.1 = viewport }

                centers[centerIndex] = center
            }

            for _ in 0 ..< scenario.rectsPerFrame {
                let clusterIndex = Int(rng.nextUInt32() % UInt32(clusterCount))
                let center = centers[clusterIndex]

                let width = UInt32(rng.nextInt(in: 8 ... 96))
                let height = UInt32(rng.nextInt(in: 8 ... 96))

                let jitterX = rng.nextInt(in: -128 ... 128)
                let jitterY = rng.nextInt(in: -128 ... 128)
                let x = center.0 &+ jitterX &- Int32(width / 2)
                let y = center.1 &+ jitterY &- Int32(height / 2)

                appendInt32LE(x, to: &data)
                appendInt32LE(y, to: &data)
                appendUInt32LE(width, to: &data)
                appendUInt32LE(height, to: &data)
            }
        }
    }

    return data
}

let options = parseArguments()
let outputURL = URL(fileURLWithPath: options.output)
let outputDirectory = outputURL.deletingLastPathComponent()

try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
let data = generateWorkloadData(frames: options.frames, seed: options.seed)
try data.write(to: outputURL)

print("Wrote workload to \(outputURL.path) (\(data.count) bytes)")
