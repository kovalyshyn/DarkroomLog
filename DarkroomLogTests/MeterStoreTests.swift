import Testing
@testable import DarkroomLog

@MainActor
struct MeterStoreTests {
    private func frame(ev: Double, lum: Double = 0.18, high: Bool = false, low: Bool = false, atLimit: Bool = false) -> MeterFrame {
        let spot = CellReading(ev100: ev, luminance: lum, clippedHigh: high, clippedLow: low)
        return MeterFrame(spot: spot, cells: [], exposureAtLimit: atLimit)
    }

    @Test func storesAverageOfFrames() {
        let s = MeterStore()
        #expect(s.beginMeasure())
        #expect(s.finishMeasure([frame(ev: 10), frame(ev: 11), frame(ev: 12)]) == .stored)
        #expect(s.readings == [11])
        #expect(s.displayedEV100 == 11)
        #expect(!s.isMeasuring)
    }

    @Test func noFrameStoresNothing() {
        let s = MeterStore()
        _ = s.beginMeasure()
        #expect(s.finishMeasure([]) == .noFrame)
        #expect(s.readings.isEmpty)
        #expect(!s.isMeasuring)
    }

    @Test func secondBeginIsRejectedWhileMeasuring() {
        let s = MeterStore()
        #expect(s.beginMeasure())
        #expect(!s.beginMeasure())
        _ = s.finishMeasure([frame(ev: 10)])
        #expect(s.beginMeasure())
    }

    @Test func eleventhIsRejected() {
        let s = MeterStore()
        for i in 0..<10 {
            _ = s.beginMeasure()
            #expect(s.finishMeasure([frame(ev: Double(i))]) == .stored)
        }
        _ = s.beginMeasure()
        #expect(s.finishMeasure([frame(ev: 99)]) == .memoryFull)
        #expect(s.readings.count == 10)
        #expect(s.readings.last == 9)
    }

    @Test func lowAndOverStoreNothing() {
        let s = MeterStore()
        _ = s.beginMeasure()
        #expect(s.finishMeasure([frame(ev: 1, lum: 0.02, atLimit: true)]) == .low)
        _ = s.beginMeasure()
        #expect(s.finishMeasure([frame(ev: 16, high: true)]) == .over)
        #expect(s.readings.isEmpty)
    }

    /// A spot crushed to black has no real value (it reads the luminance floor), whatever the camera's limit flag says.
    @Test func crushedSpotIsLowEvenWhenNotAtLimit() {
        let s = MeterStore()
        _ = s.beginMeasure()
        #expect(s.finishMeasure([frame(ev: -4, lum: 0, low: true, atLimit: false)]) == .low)
        #expect(s.readings.isEmpty)
    }

    @Test func darkSpotBelowLimitIsNotLow() {
        let s = MeterStore()
        _ = s.beginMeasure()
        #expect(s.finishMeasure([frame(ev: 5, lum: 0.02, atLimit: false)]) == .stored)
    }

    @Test func averageToggleAndReset() {
        let s = MeterStore()
        s.toggleAverage()
        #expect(!s.showingAverage)
        #expect(!s.canAverage)
        for ev in [9.1, 12.6] {
            _ = s.beginMeasure()
            _ = s.finishMeasure([frame(ev: ev)])
        }
        s.toggleAverage()
        #expect(s.showingAverage)
        #expect(abs(s.displayedEV100! - 10.85) < 1e-9)
        _ = s.beginMeasure()
        _ = s.finishMeasure([frame(ev: 11.3)])
        #expect(!s.showingAverage)
        #expect(s.displayedEV100 == 11.3)
        #expect(abs(s.spread! - 3.5) < 1e-9)
        s.toggleAverage()
        s.clear()
        #expect(!s.showingAverage)
        #expect(s.displayedEV100 == nil)
        #expect(s.spread == nil)
    }

    // The camera data line must describe the frame behind the shown reading, not whatever the camera sees now.
    @Test func measuredFrameReplacesLiveOne() {
        let s = MeterStore()
        #expect(s.measuredFrame == nil)
        _ = s.finishMeasure([frame(ev: 10), frame(ev: 12)])
        #expect(s.measuredFrame?.spot.ev100 == 12)
        #expect(s.finishMeasure([frame(ev: 16, high: true)]) == .over)
        #expect(s.measuredFrame?.spot.ev100 == 12)
        _ = s.finishMeasure([frame(ev: 8)])
        s.toggleAverage()
        #expect(s.measuredFrame == nil)
        s.clear()
        #expect(s.measuredFrame == nil)
    }

    // Spot wants the narrow tele circle, Zones the whole scene; a hand-picked lens is remembered per mode.
    @Test func lensFollowsModeUntilPickedByHand() {
        let wide = MeterLens(id: "w", label: "1×", isWide: true)
        let tele = MeterLens(id: "t", label: "4×", isWide: false)
        let s = MeterStore()
        #expect(s.preferredLens(for: .spot, in: [wide, tele]) == tele)
        #expect(s.preferredLens(for: .zones, in: [wide, tele]) == wide)
        #expect(s.preferredLens(for: .spot, in: [wide]) == wide)
        #expect(s.preferredLens(for: .spot, in: []) == nil)

        s.pickLens(wide, for: .spot)
        #expect(s.preferredLens(for: .spot, in: [wide, tele]) == wide)
        #expect(s.preferredLens(for: .zones, in: [wide, tele]) == wide)
        s.pickLens(tele, for: .zones)
        #expect(s.preferredLens(for: .zones, in: [wide, tele]) == tele)
    }

    @Test func reference() {
        let s = MeterStore()
        #expect(s.referenceEV100(live: nil) == nil)
        #expect(s.referenceEV100(live: frame(ev: 8)) == 8)
        _ = s.beginMeasure()
        _ = s.finishMeasure([frame(ev: 10)])
        #expect(s.referenceEV100(live: frame(ev: 8)) == 10)
    }
}
