import Testing
import CoreGraphics
@testable import DarkroomLog

@MainActor
struct MeterFrameAnalyzerTests {
    /// EVcam = 15.
    private func analyze(_ width: Int, _ height: Int, bytesPerRow: Int? = nil, atLimit: Bool = false,
                         fill: (Int, Int) -> UInt8) -> MeterFrame {
        let stride = bytesPerRow ?? width
        var bytes = [UInt8](repeating: 77, count: stride * height)   // padding holds junk on purpose
        for y in 0..<height {
            for x in 0..<width { bytes[y * stride + x] = fill(x, y) }
        }
        let exposure = FrameExposure(aperture: 16, duration: 1.0 / 128, iso: 100, atLimit: atLimit)
        return bytes.withUnsafeBufferPointer {
            FrameAnalyzer.analyze(luma: $0, width: width, height: height, bytesPerRow: stride, exposure: exposure)
        }
    }

    @Test func uniformMidGray() {
        let f = analyze(400, 300) { _, _ in 104 }
        #expect(f.cells.count == 37)
        #expect(abs(f.spot.ev100 - 15) < 0.05)
        #expect(f.cells.allSatisfy { abs($0.ev100 - 15) < 0.05 && !$0.clippedHigh && !$0.clippedLow })
    }

    @Test func brighterHalfReadsHigher() {
        let f = analyze(400, 300) { x, _ in x < 200 ? 104 : 151 }
        let left = f.cells[HexGrid.cellIndex(at: CGPoint(x: -0.7, y: 0))!]
        let right = f.cells[HexGrid.cellIndex(at: CGPoint(x: 0.7, y: 0))!]
        #expect(abs((right.ev100 - left.ev100) - 1) < 0.1)
    }

    @Test func blackFrameStaysFinite() {
        let f = analyze(400, 300) { _, _ in 0 }
        #expect(f.spot.clippedLow && f.spot.ev100.isFinite)
        #expect(f.cells.allSatisfy { $0.clippedLow && $0.ev100.isFinite })
    }

    @Test func whiteFrameIsClippedHigh() {
        let f = analyze(400, 300) { _, _ in 255 }
        #expect(f.spot.clippedHigh && f.cells.allSatisfy(\.clippedHigh))
    }

    @Test func spotIsSmallerThanCenterCell() {
        let f = analyze(400, 300) { x, y in abs(x - 200) < 6 && abs(y - 150) < 6 ? 200 : 104 }
        #expect(f.spot.ev100 > f.cells[0].ev100 + 0.5)
    }

    @Test func portraitAndRowPadding() {
        let f = analyze(300, 400, bytesPerRow: 320) { _, _ in 104 }
        #expect(abs(f.spot.ev100 - 15) < 0.05)
        #expect(f.cells.allSatisfy { abs($0.ev100 - 15) < 0.05 })
    }

    @Test func limitFlagPassesThrough() {
        #expect(analyze(400, 300, atLimit: true) { _, _ in 104 }.exposureAtLimit)
        #expect(!analyze(400, 300) { _, _ in 104 }.exposureAtLimit)
    }

    @Test func shiftedMovesEveryReading() {
        let f = analyze(400, 300) { x, _ in x < 200 ? 104 : 151 }.shifted(by: 1.1)
        let plain = analyze(400, 300) { x, _ in x < 200 ? 104 : 151 }
        #expect(abs(f.spot.ev100 - plain.spot.ev100 - 1.1) < 1e-9)
        #expect(zip(f.cells, plain.cells).allSatisfy { abs($0.ev100 - $1.ev100 - 1.1) < 1e-9 && $0.luminance == $1.luminance })
        #expect(plain.shifted(by: 0).spot == plain.spot)
    }

    @Test func reportsSpotCodeAndExposure() {
        let f = analyze(400, 300) { _, _ in 104 }
        #expect(f.spotCode == 104)
        #expect(f.exposure?.aperture == 16)
    }
}
