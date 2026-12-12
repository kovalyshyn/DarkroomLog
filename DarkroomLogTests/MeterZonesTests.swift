import Testing
import CoreGraphics
@testable import DarkroomLog

@MainActor
struct MeterZonesTests {
    @Test func gridGeometry() {
        #expect(HexGrid.centers.count == 37)
        #expect(HexGrid.centers[0] == .zero)
        #expect(HexGrid.centers.allSatisfy { hypot($0.x, $0.y) < 1 })
        #expect(Set(HexGrid.centers.map { "\(Int(($0.x * 1000).rounded())),\(Int(($0.y * 1000).rounded()))" }).count == 37)
    }

    @Test func cellLookup() {
        #expect(HexGrid.cellIndex(at: .zero) == 0)
        #expect(HexGrid.cellIndex(at: CGPoint(x: 1.01, y: 0)) == nil)
        #expect(HexGrid.cellIndex(at: CGPoint(x: 0.999, y: 0)) != nil)
        for (i, c) in HexGrid.centers.enumerated() {
            #expect(HexGrid.cellIndex(at: c) == i)
        }
    }

    private func cell(_ ev: Double, high: Bool = false, low: Bool = false) -> CellReading {
        CellReading(ev100: ev, luminance: 0.18, clippedHigh: high, clippedLow: low)
    }

    @Test func rounding() {
        let v = MeterZones.values(cells: [cell(10.4), cell(10.5), cell(9.5), cell(7.2)], referenceEV100: 10)
        #expect(v == [.step(0), .step(1), .step(-1), .step(-3)])
    }

    @Test func clippedCellsCarryNoNumber() {
        #expect(MeterZones.values(cells: [cell(14, high: true), cell(3, low: true)], referenceEV100: 10) == [.over, .under])
    }

    @Test func farReferenceIsNotClamped() {
        #expect(MeterZones.values(cells: [cell(15)], referenceEV100: 6) == [.step(9)])
    }

    @Test func cellLabels() {
        #expect(MeterZonesOverlay.label(for: .step(0)) == "0")
        #expect(MeterZonesOverlay.label(for: .step(2)) == "+2")
        #expect(MeterZonesOverlay.label(for: .step(-3)) == "−3")
        #expect(MeterZonesOverlay.label(for: .over) == "+")
        #expect(MeterZonesOverlay.label(for: .under) == "−")
    }

    @Test func counting() {
        let c = MeterZones.counts([.step(-1), .step(0), .step(0), .over, .under, .under, .step(9)])
        #expect(c.under == 2 && c.over == 1)
        #expect(c.steps.map(\.step) == [-1, 0, 9])
        #expect(c.steps.map(\.count) == [1, 2, 1])
    }
}
