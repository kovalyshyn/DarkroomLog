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
        #expect(MeterMath.isoSeries.count == 22)
        #expect(MeterMath.isoSeries.first == 25 && MeterMath.isoSeries.last == 3200)
        #expect(MeterMath.apertures.map(\.label) == ["f/1", "f/1.4", "f/2", "f/2.8", "f/4", "f/5.6", "f/8", "f/11", "f/16", "f/22", "f/32"])
    }

    @Test func averageAndSpread() {
        #expect(MeterMath.average([]) == nil)
        #expect(MeterMath.average([10, 12]) == 11)
        #expect(MeterMath.spread([10]) == nil)
        #expect(abs(MeterMath.spread([9.1, 12.6, 11.3])! - 3.5) < 1e-9)
    }
}
