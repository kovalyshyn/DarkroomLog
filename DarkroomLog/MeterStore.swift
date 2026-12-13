import Foundation
import Observation

enum MeterMode: String {
    case spot, zones
}

enum MeasureResult: Equatable {
    case stored, memoryFull, low, over, noFrame
}

/// Spot meter state: up to ten readings, kept in RAM only.
/// Readings are EV at ISO 100 without calibration; the screen applies film ISO and calibration when showing them.
@Observable
final class MeterStore {
    static let capacity = 10
    /// A spot darker than this while the camera is at its limit is not a trustworthy reading (1 stop under mid-grey).
    private static let lowLuminance = 0.09

    var mode: MeterMode = .spot
    private(set) var readings: [Double] = []
    private(set) var showingAverage = false
    private var lastFrame: MeterFrame?
    /// Lens picked by hand for a mode (true = wide); until then the mode's default applies.
    private var pickedWide: [MeterMode: Bool] = [:]
    private(set) var isMeasuring = false

    /// Returns `false` when a measurement is already in flight, so a held or repeated press measures once.
    func beginMeasure() -> Bool {
        if isMeasuring { return false }
        isMeasuring = true
        return true
    }

    func finishMeasure(_ frames: [MeterFrame]) -> MeasureResult {
        isMeasuring = false
        guard let last = frames.last else { return .noFrame }
        if last.spot.clippedHigh { return .over }
        if last.spot.clippedLow { return .low }
        if last.exposureAtLimit && last.spot.luminance < Self.lowLuminance { return .low }
        if readings.count >= Self.capacity { return .memoryFull }
        guard let ev = MeterMath.average(frames.map(\.spot.ev100)), ev.isFinite else { return .noFrame }
        readings.append(ev)
        lastFrame = last
        showingAverage = false
        return .stored
    }

    func toggleAverage() {
        guard canAverage else { return }
        showingAverage.toggle()
    }

    func clear() {
        readings.removeAll()
        lastFrame = nil
        showingAverage = false
    }

    var canAverage: Bool { readings.count >= 2 }

    var displayedEV100: Double? {
        showingAverage ? MeterMath.average(readings) : readings.last
    }

    /// The frame behind the shown reading; nil while live or while the average is shown.
    var measuredFrame: MeterFrame? { showingAverage ? nil : lastFrame }

    var spread: Double? { MeterMath.spread(readings) }

    /// Spot defaults to the tele lens (a narrow circle), Zones to the wide one (the whole scene).
    func preferredLens(for mode: MeterMode, in lenses: [MeterLens]) -> MeterLens? {
        let wantsWide = pickedWide[mode] ?? (mode == .zones)
        return lenses.first(where: { $0.isWide == wantsWide }) ?? lenses.first
    }

    func pickLens(_ lens: MeterLens, for mode: MeterMode) {
        pickedWide[mode] = lens.isWide
    }

    /// What the zone map is measured against: the shown reading, or the live centre before any reading exists.
    func referenceEV100(live: MeterFrame?) -> Double? {
        displayedEV100 ?? live?.spot.ev100
    }
}
