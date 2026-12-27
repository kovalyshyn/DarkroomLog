import Foundation
import Testing
@testable import DarkroomLog

@MainActor
struct MeterMathTests {
    @Test func cameraEV() {
        #expect(abs(MeterMath.cameraEV100(aperture: 16, duration: 1.0 / 128, iso: 100) - 15) < 1e-9)
        #expect(abs(MeterMath.cameraEV100(aperture: 16, duration: 1.0 / 128, iso: 400) - 13) < 1e-9)
    }

    @Test func midGrayAddsNothing() {
        #expect(abs(MeterMath.sceneEV100(cameraEV100: 10, luminance: 0.18) - 10) < 1e-9)
        #expect(abs(MeterMath.sceneEV100(cameraEV100: 10, luminance: 0.36) - 11) < 1e-9)
    }

    @Test func rec709Inverse() {
        #expect(MeterMath.linear(fromRec709: 0) == 0)
        #expect(abs(MeterMath.linear(fromRec709: 1) - 1) < 1e-9)
        #expect(abs(MeterMath.linear(fromRec709: 0.409) - 0.18) < 0.005)
    }

    @Test func filmEVShiftsWithISOAndCalibration() {
        #expect(abs(MeterMath.filmEV(ev100: 10, iso: 400, calibration: 0) - 12) < 1e-9)
        #expect(abs(MeterMath.filmEV(ev100: 10, iso: 100, calibration: -0.4) - 9.6) < 1e-9)
    }

    @Test func sunny16() {
        let t = MeterMath.shutterSeconds(aperture: 16, filmEV: 15)
        #expect(MeterMath.shutterLabel(seconds: t) == "1/125")
    }

    @Test func labels() {
        #expect(MeterMath.shutterLabel(seconds: 1) == "1s")
        #expect(MeterMath.shutterLabel(seconds: 1.0 / 8000) == "1/8000")
        #expect(MeterMath.shutterLabel(seconds: 1.0 / 20000) == "—")
        #expect(MeterMath.shutterLabel(seconds: 30) == "30s")
        #expect(MeterMath.shutterLabel(seconds: 45) == "45s")
        #expect(MeterMath.shutterLabel(seconds: 150) == "2m 30s")
        #expect(MeterMath.shutterLabel(seconds: 120) == "2m")
    }

    @Test func series() {
        #expect(MeterMath.isoSeries.count == 44)
        #expect(Array(MeterMath.isoSeries.prefix(11)) == [0.3, 0.4, 0.5, 0.6, 0.8, 1, 1.2, 1.6, 2, 2.5, 3])
        #expect(Array(MeterMath.isoSeries.dropFirst(10).prefix(10)) == [3, 4, 5, 6, 8, 10, 12, 16, 20, 25])
        #expect(MeterMath.isoSeries.last == 6400)
        #expect(MeterMath.isoSeries == MeterMath.isoSeries.sorted())
        #expect(MeterMath.apertures.map(\.label) == ["f/1", "f/1.4", "f/2", "f/2.8", "f/4", "f/5.6", "f/8", "f/11", "f/16", "f/22", "f/32"])
    }

    @Test func isoLabels() {
        #expect(MeterMath.isoLabel(0.3) == "0.3")
        #expect(MeterMath.isoLabel(2.5) == "2.5")
        #expect(MeterMath.isoLabel(1) == "1")
        #expect(MeterMath.isoLabel(400) == "400")
    }

    @Test func filmEVBelowISOOne() {
        #expect(abs(MeterMath.filmEV(ev100: 10, iso: 0.5, calibration: 0) - (10 + log2(0.005))) < 1e-9)
    }

    @Test func longShutterLabels() {
        #expect(MeterMath.shutterLabel(seconds: 3599) == "59m 59s")
        #expect(MeterMath.shutterLabel(seconds: 5400) == "1h 30m")
        #expect(MeterMath.shutterLabel(seconds: 7200) == "2h")
    }

    @Test func reciprocityLeavesShortTimesAlone() {
        #expect(MeterMath.reciprocityCorrected(seconds: 0.5, exponent: 1.31) == 0.5)
        #expect(MeterMath.reciprocityCorrected(seconds: 1, exponent: 1.31) == 1)
        #expect(MeterMath.reciprocityCorrected(seconds: 1.0 / 125, exponent: 1.5) == 1.0 / 125)
    }

    @Test func reciprocityLengthensLongTimes() {
        #expect(abs(MeterMath.reciprocityCorrected(seconds: 4, exponent: 1.31) - 6.147) < 0.01)
        #expect(abs(MeterMath.reciprocityCorrected(seconds: 30, exponent: 1.31) - 86.1) < 0.1)
        #expect(MeterMath.reciprocityCorrected(seconds: 30, exponent: 1) == 30)
    }

    @Test func reciprocityExponentIsClampedAndSnapped() {
        #expect(MeterMath.normalizedReciprocityExponent(2) == 1.5)
        #expect(MeterMath.normalizedReciprocityExponent(0.5) == 1)
        #expect(MeterMath.normalizedReciprocityExponent(1.314) == 1.31)
        #expect(MeterMath.normalizedReciprocityExponent(.nan) == 1.31)
    }

    @Test func bellowsStops() {
        #expect(MeterMath.bellowsStops(focalLength: 150, extension: 150) == 0)
        #expect(abs(MeterMath.bellowsStops(focalLength: 150, extension: 300) - 2) < 1e-9)
        #expect(abs(MeterMath.bellowsStops(focalLength: 150, extension: 210) - 0.971) < 0.001)
    }

    @Test func bellowsStopsIgnoreImpossibleInput() {
        #expect(MeterMath.bellowsStops(focalLength: 150, extension: 100) == 0)
        #expect(MeterMath.bellowsStops(focalLength: 0, extension: 100) == 0)
        #expect(MeterMath.bellowsStops(focalLength: .nan, extension: 100) == 0)
    }

    @Test func bellowsAppliesBeforeReciprocity() {
        #expect(MeterMath.exposureSeconds(metered: 1, bellowsStops: 2, reciprocityExponent: nil) == 4)
        #expect(abs(MeterMath.exposureSeconds(metered: 1, bellowsStops: 2, reciprocityExponent: 1.31) - 6.147) < 0.01)
        #expect(MeterMath.exposureSeconds(metered: 0.01, bellowsStops: 0, reciprocityExponent: 1.31) == 0.01)
    }

    @Test func stopsLabel() {
        #expect(MeterMath.stopsLabel(0) == "0")
        #expect(MeterMath.stopsLabel(0.971) == "+1.0")
        #expect(MeterMath.stopsLabel(2) == "+2.0")
    }

    @Test func calibrationLabel() {
        #expect(MeterMath.calibrationLabel(0) == "0.0 EV")
        #expect(MeterMath.calibrationLabel(-0.4) == "−0.4 EV")
        #expect(MeterMath.calibrationLabel(1.25) == "+1.3 EV")
        #expect(MeterMath.calibrationLabel(-0.04) == "0.0 EV")
    }

    @Test func calibrationIsRoundedAndClamped() {
        #expect(MeterMath.normalizedCalibration(0.1 + 0.2) == 0.3)
        #expect(MeterMath.normalizedCalibration(-0.30000000000000004) == -0.3)
        #expect(MeterMath.normalizedCalibration(3.4) == 3.0)
        #expect(MeterMath.normalizedCalibration(-9) == -3.0)
        #expect(MeterMath.normalizedCalibration(.nan) == 0)
    }

    @Test func averageAndSpread() {
        #expect(MeterMath.average([]) == nil)
        #expect(MeterMath.average([10, 12]) == 11)
        #expect(MeterMath.spread([10]) == nil)
        #expect(abs(MeterMath.spread([9.1, 12.6, 11.3])! - 3.5) < 1e-9)
    }
}
