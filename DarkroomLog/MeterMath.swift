import Foundation

/// Pure exposure math for the spot meter. No camera, no UI — called from the
/// capture queue as well as the main actor, hence `nonisolated`.
nonisolated enum MeterMath {
    /// Nominal film speeds in third stops, ISO 0.3…6400.
    static let isoSeries: [Double] = [
        0.3, 0.4, 0.5, 0.6, 0.8, 1, 1.2, 1.6, 2, 2.5,
        3, 4, 5, 6, 8, 10, 12, 16, 20,
        25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800,
        1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400,
    ]

    /// "400", "2.5", "0.3" — no trailing ".0" on whole speeds.
    static func isoLabel(_ iso: Double) -> String {
        iso == iso.rounded() ? String(Int(iso)) : String(format: "%.1f", iso)
    }

    /// Full-stop apertures f/1…f/32. `value` is the exact sqrt(2)^i, not the nominal label.
    static let apertures: [(label: String, value: Double)] = {
        let labels = ["f/1", "f/1.4", "f/2", "f/2.8", "f/4", "f/5.6", "f/8", "f/11", "f/16", "f/22", "f/32"]
        return labels.enumerated().map { (label: $1, value: pow(2.0, Double($0) / 2)) }
    }()

    /// Third-stop shutter labels for k = -39…15, where T = 2^(k/3) seconds.
    private static let shutterLabels: [String] = [
        "1/8000", "1/6400", "1/5000", "1/4000", "1/3200", "1/2500", "1/2000", "1/1600", "1/1250",
        "1/1000", "1/800", "1/640", "1/500", "1/400", "1/320", "1/250", "1/200", "1/160", "1/125",
        "1/100", "1/80", "1/60", "1/50", "1/40", "1/30", "1/25", "1/20", "1/15", "1/13", "1/10",
        "1/8", "1/6", "1/5", "1/4", "0.3s", "0.4s", "0.5s", "0.6s", "0.8s", "1s", "1.3s", "1.6s",
        "2s", "2.5s", "3.2s", "4s", "5s", "6s", "8s", "10s", "13s", "15s", "20s", "25s", "30s",
    ]
    private static let minShutterStep = -39

    /// EV the camera's own exposure settings correspond to, normalised to ISO 100.
    static func cameraEV100(aperture: Double, duration: Double, iso: Double) -> Double {
        log2(aperture * aperture / duration) - log2(iso / 100)
    }

    /// Inverse Rec. 709 transfer function: encoded 0…1 → linear 0…1.
    static func linear(fromRec709 v: Double) -> Double {
        v < 0.081 ? v / 4.5 : pow((v + 0.099) / 1.099, 1 / 0.45)
    }

    /// EV (ISO 100) of an area whose linear luminance is `luminance`; mid-grey (0.18) adds nothing.
    static func sceneEV100(cameraEV100: Double, luminance: Double) -> Double {
        cameraEV100 + log2(luminance / 0.18)
    }

    static func filmEV(ev100: Double, iso: Double, calibration: Double) -> Double {
        ev100 + log2(iso / 100) + calibration
    }

    /// Exact shutter time in seconds for an aperture at a given film EV.
    static func shutterSeconds(aperture: Double, filmEV: Double) -> Double {
        aperture * aperture / pow(2, filmEV)
    }

    static func shutterLabel(seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "—" }
        let k = Int((3 * log2(seconds)).rounded())
        let index = k - minShutterStep
        if index < 0 { return "—" }
        if index < shutterLabels.count { return localizedUnit(shutterLabels[index]) }
        let total = Int(seconds.rounded())
        if total < 60 { return String(localized: "\(total)s") }
        if total < 3600 {
            let m = total / 60, s = total % 60
            return s == 0 ? String(localized: "\(m)m") : String(localized: "\(m)m \(s)s")
        }
        let minutes = Int((seconds / 60).rounded())
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? String(localized: "\(h)h") : String(localized: "\(h)h \(m)m")
    }

    /// "2.5s" with the seconds unit in the app's language; fractions like "1/60" carry no unit.
    private static func localizedUnit(_ label: String) -> String {
        guard label.hasSuffix("s") else { return label }
        let value = String(label.dropLast())
        return String(localized: "\(value)s")
    }

    static let reciprocityExponentRange: ClosedRange<Double> = 1...1.5
    static let defaultReciprocityExponent = 1.31

    /// Schwarzschild correction: metered times over 1 s become t^p; shorter ones are left alone.
    static func reciprocityCorrected(seconds: Double, exponent: Double) -> Double {
        seconds > 1 ? pow(seconds, exponent) : seconds
    }

    /// Exponent snapped to 0.01 and kept inside 1.00…1.50.
    static func normalizedReciprocityExponent(_ value: Double) -> Double {
        guard value.isFinite else { return defaultReciprocityExponent }
        let snapped = (value * 100).rounded() / 100
        return min(reciprocityExponentRange.upperBound, max(reciprocityExponentRange.lowerBound, snapped))
    }

    /// Extra exposure, in stops, for a lens racked out past infinity focus: 2·log2(extension / focal length).
    static func bellowsStops(focalLength: Double, extension: Double) -> Double {
        guard focalLength.isFinite, `extension`.isFinite, focalLength > 0, `extension` > focalLength else { return 0 }
        return 2 * log2(`extension` / focalLength)
    }

    /// Time to set on the camera: bellows factor first, then reciprocity on the lengthened time.
    static func exposureSeconds(metered: Double, bellowsStops: Double, reciprocityExponent: Double?) -> Double {
        let extended = metered * pow(2, max(0, bellowsStops))
        guard let exponent = reciprocityExponent else { return extended }
        return reciprocityCorrected(seconds: extended, exponent: exponent)
    }

    static func stopsLabel(_ stops: Double) -> String {
        let v = (stops * 10).rounded() / 10
        return v == 0 ? "0" : String(format: "%+.1f", v)
    }

    static let calibrationRange: ClosedRange<Double> = -3...3

    /// Calibration snapped to 0.1 EV and kept inside ±3 EV; stepping in 0.1 would otherwise drift (0.1 + 0.2 ≠ 0.3).
    static func normalizedCalibration(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        let snapped = (value * 10).rounded() / 10
        return min(calibrationRange.upperBound, max(calibrationRange.lowerBound, snapped))
    }

    static func calibrationLabel(_ value: Double) -> String {
        let v = normalizedCalibration(value)
        if v == 0 { return "0.0 EV" }
        return (v > 0 ? "+" : "−") + String(format: "%.1f EV", abs(v))
    }

    static func average(_ evs: [Double]) -> Double? {
        evs.isEmpty ? nil : evs.reduce(0, +) / Double(evs.count)
    }

    static func spread(_ evs: [Double]) -> Double? {
        guard evs.count >= 2, let lo = evs.min(), let hi = evs.max() else { return nil }
        return hi - lo
    }
}
