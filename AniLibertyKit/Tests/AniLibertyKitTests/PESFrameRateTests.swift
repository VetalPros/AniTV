@testable import AniLibertyKit
import Foundation
import Testing

@Suite("PES frame rate")
struct PESFrameRateTests {
    @Test("A recorded segment reports 23.976 from its PES timestamps")
    func recordedSegment() async throws {
        let data = try fixture()
        let measurement = try #require(await PESFrameRate.measure(from: data))
        #expect(measurement.rate == 23.976)
        #expect(measurement.steps >= 10)
    }

    @Test("A stream without video PES timestamps yields nothing")
    func noTimestamps() async {
        let data = Data(repeating: 0x00, count: 188 * 12)
        #expect(await PESFrameRate.measure(from: data) == nil)
    }

    @Test("Jitter with no agreed step yields nothing")
    func jumpingSteps() async {
        // Alternating 2000/6000 ticks: neither is a frame, and neither is within 25 % of the median.
        let data = stream(dts: [0, 2000, 8000, 10000, 16000, 18000, 24000, 26000, 32000])
        #expect(await PESFrameRate.measure(from: data) == nil)
    }

    @Test("A two-frame step is discarded, not averaged in")
    func doubleStepsDiscarded() async {
        // 3754 ticks is one frame at 23.976; every fourth interval is twice that.
        var values: [Int64] = [1_000_000]
        for index in 0 ..< 12 {
            let last = values[values.count - 1]
            values.append(last + (index % 4 == 3 ? 7508 : 3754))
        }
        let measurement = try? #require(await PESFrameRate.measure(from: stream(dts: values)))
        #expect(measurement?.rate == 23.976)
        #expect(measurement?.steps == 9)
    }

    @Test("Random bytes yield nothing")
    func garbage() async {
        var generator = SystemRandomNumberGenerator()
        var data = Data(count: 20000)
        data.withUnsafeMutableBytes { buffer in
            for index in buffer.indices {
                buffer[index] = UInt8.random(in: 0 ... 255, using: &generator)
            }
        }
        #expect(await PESFrameRate.measure(from: data) == nil)
    }

    // MARK: - Helpers

    private func fixture() throws -> Data {
        let url = try #require(
            Bundle.module.url(
                forResource: "pes-480p-first-100k",
                withExtension: "ts",
                subdirectory: "Fixtures"
            )
        )
        return try Data(contentsOf: url)
    }

    /// One TS packet per timestamp, PES stream id 0xE0, PTS equal to DTS.
    private func stream(dts: [Int64]) -> Data {
        var data = Data()
        for value in dts {
            var packet = [UInt8](repeating: 0xFF, count: 188)
            packet[0] = 0x47
            packet[1] = 0x41
            packet[2] = 0x00
            packet[3] = 0x10
            packet[4] = 0x00
            packet[5] = 0x00
            packet[6] = 0x01
            packet[7] = 0xE0
            packet[8] = 0x00
            packet[9] = 0x00
            packet[10] = 0x80
            packet[11] = 0xC0
            packet[12] = 10
            writeTimestamp(value, into: &packet, at: 13)
            writeTimestamp(value, into: &packet, at: 18)
            data.append(contentsOf: packet)
        }
        return data
    }

    private func writeTimestamp(_ value: Int64, into packet: inout [UInt8], at offset: Int) {
        packet[offset] = 0x21 | UInt8((value >> 29) & 0x0E)
        packet[offset + 1] = UInt8((value >> 22) & 0xFF)
        packet[offset + 2] = 0x01 | UInt8((value >> 14) & 0xFE)
        packet[offset + 3] = UInt8((value >> 7) & 0xFF)
        packet[offset + 4] = 0x01 | UInt8((value << 1) & 0xFE)
    }
}
