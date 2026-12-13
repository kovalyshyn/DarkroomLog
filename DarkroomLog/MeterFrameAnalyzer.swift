import CoreGraphics
import Foundation

/// The camera's own exposure for one frame.
nonisolated struct FrameExposure: Sendable {
    let aperture: Double
    let duration: Double
    let iso: Double
    /// The camera has run out of ISO and shutter time: it cannot expose any brighter.
    let atLimit: Bool
    /// The camera's own scene-brightness estimate (APEX Bv) from the frame metadata, when present. Diagnostics only.
    var brightnessValue: Double? = nil
}

/// One analysed video frame: the spot circle and the 37 zone cells.
nonisolated struct MeterFrame: Sendable {
    let spot: CellReading
    let cells: [CellReading]
    let exposureAtLimit: Bool
    /// Diagnostics: the camera exposure behind this frame and the spot's mean 8-bit luma code.
    var exposure: FrameExposure? = nil
    var spotCode: Double? = nil
    /// Diagnostics: mean 8-bit luma code of the whole frame.
    var frameCode: Double? = nil
    /// Diagnostics: mean 8-bit luma code of the central window the brightness value is taken to describe.
    var referenceCode: Double? = nil

    /// The same frame with every EV moved by `ev` (per-lens trim).
    func shifted(by ev: Double) -> MeterFrame {
        guard ev != 0 else { return self }
        func move(_ c: CellReading) -> CellReading {
            CellReading(ev100: c.ev100 + ev, luminance: c.luminance, clippedHigh: c.clippedHigh, clippedLow: c.clippedLow)
        }
        return MeterFrame(spot: move(spot), cells: cells.map(move), exposureAtLimit: exposureAtLimit,
                          exposure: exposure, spotCode: spotCode, frameCode: frameCode, referenceCode: referenceCode)
    }
}

nonisolated enum MeterTuning {
    /// Spot circle diameter as a fraction of the frame's short side.
    static let spotDiameterFraction = 0.06
    /// Starting thresholds on the 8-bit luma code; to be refined on a real device.
    static let clipHighCode: UInt8 = 250
    static let clipLowCode: UInt8 = 12
    /// A cell counts as clipped when this share of its pixels is past a threshold.
    static let clippedShare = 0.5
    /// Floor applied before log2 so a black frame stays finite.
    static let minLuminance = 1e-4
    /// EV(ISO 100) of the central window's mean luminance = the camera's brightness value + this.
    /// Measured against a film camera's spot meter (sky and indoor wall, wide and tele, two days): 3.2…3.9.
    static let brightnessValueOffset = 3.6
    /// Side of the centred square the brightness value describes, as a fraction of the frame's short side.
    /// The camera meters around its exposure point (the centre), not over the whole frame.
    static let referenceWindowFraction = 0.4
    /// Every n-th pixel in each direction feeds the whole-frame mean.
    static let frameMeanStride = 4
}

nonisolated enum FrameAnalyzer {
    /// Samples per side of the analysed square for the zone cells.
    private static let gridSamples = 160

    /// Luma code → linear luminance.
    private static let linearTable: [Double] = (0...255).map { MeterMath.linear(fromRec709: Double($0) / 255) }

    /// Cell index for each sample of the square; -1 outside the preview circle.
    private static let cellMap: [Int8] = {
        var map = [Int8](repeating: -1, count: gridSamples * gridSamples)
        for j in 0..<gridSamples {
            for i in 0..<gridSamples {
                let p = CGPoint(x: (CGFloat(i) + 0.5) / CGFloat(gridSamples) * 2 - 1,
                                y: (CGFloat(j) + 0.5) / CGFloat(gridSamples) * 2 - 1)
                if let index = HexGrid.cellIndex(at: p) { map[j * gridSamples + i] = Int8(index) }
            }
        }
        return map
    }()

    private struct Accumulator {
        var sum = 0.0
        var codeSum = 0
        var count = 0
        var high = 0
        var low = 0

        mutating func add(_ code: UInt8) {
            sum += FrameAnalyzer.linearTable[Int(code)]
            codeSum += Int(code)
            count += 1
            if code >= MeterTuning.clipHighCode { high += 1 }
            if code <= MeterTuning.clipLowCode { low += 1 }
        }

        func reading(cameraEV100: Double) -> CellReading {
            guard count > 0 else {
                return CellReading(ev100: MeterMath.sceneEV100(cameraEV100: cameraEV100, luminance: MeterTuning.minLuminance),
                                   luminance: 0, clippedHigh: false, clippedLow: true)
            }
            let mean = sum / Double(count)
            let n = Double(count)
            return CellReading(
                ev100: MeterMath.sceneEV100(cameraEV100: cameraEV100, luminance: max(mean, MeterTuning.minLuminance)),
                luminance: mean,
                clippedHigh: Double(high) / n >= MeterTuning.clippedShare,
                clippedLow: Double(low) / n >= MeterTuning.clippedShare)
        }
    }

    /// `luma` is a full-range Y plane (0…255), rows `bytesPerRow` apart, already oriented like the screen.
    /// The analysed area is the centred square on the short side; its inscribed circle is the round preview.
    static func analyze(luma: UnsafeBufferPointer<UInt8>, width: Int, height: Int, bytesPerRow: Int,
                        exposure: FrameExposure) -> MeterFrame {
        // Whole-frame mean, for diagnostics.
        var whole = Accumulator()
        if width > 0, height > 0, luma.count >= (height - 1) * bytesPerRow + width {
            let step = MeterTuning.frameMeanStride
            for y in stride(from: step / 2, to: height, by: step) {
                for x in stride(from: step / 2, to: width, by: step) { whole.add(luma[y * bytesPerRow + x]) }
            }
        }

        // Central window: what the camera's own brightness value describes.
        var window = Accumulator()
        let windowSide = Int(Double(min(width, height)) * MeterTuning.referenceWindowFraction)
        if windowSide > 0, luma.count >= (height - 1) * bytesPerRow + width {
            let wx = (width - windowSide) / 2, wy = (height - windowSide) / 2
            let step = max(1, windowSide / 64)
            for y in stride(from: wy + step / 2, to: wy + windowSide, by: step) {
                for x in stride(from: wx + step / 2, to: wx + windowSide, by: step) { window.add(luma[y * bytesPerRow + x]) }
            }
        }
        let referenceLuminance = window.count > 0 ? window.sum / Double(window.count) : 0

        // The absolute level comes from the camera's brightness value when the frame carries one: it tracks a
        // real meter far better than aperture/shutter/ISO, which miss the gain hidden in the tone curve.
        // Pixels then only supply ratios to the central window.
        let cameraEV: Double
        if let bv = exposure.brightnessValue, bv.isFinite, referenceLuminance > 0 {
            cameraEV = bv + MeterTuning.brightnessValueOffset
                - log2(max(referenceLuminance, MeterTuning.minLuminance) / 0.18)
        } else {
            cameraEV = MeterMath.cameraEV100(aperture: exposure.aperture, duration: exposure.duration, iso: exposure.iso)
        }
        let side = min(width, height)
        let x0 = (width - side) / 2
        let y0 = (height - side) / 2

        var cells = [Accumulator](repeating: Accumulator(), count: HexGrid.centers.count)
        if side > 0, luma.count >= (y0 + side - 1) * bytesPerRow + x0 + side {
            let n = gridSamples
            for j in 0..<n {
                let y = y0 + min(side - 1, (2 * j + 1) * side / (2 * n))
                for i in 0..<n {
                    let cell = cellMap[j * n + i]
                    if cell < 0 { continue }
                    let x = x0 + min(side - 1, (2 * i + 1) * side / (2 * n))
                    cells[Int(cell)].add(luma[y * bytesPerRow + x])
                }
            }
        }

        var spot = Accumulator()
        if side > 0, luma.count >= (y0 + side - 1) * bytesPerRow + x0 + side {
            let radius = Double(side) * MeterTuning.spotDiameterFraction / 2
            let cx = Double(width) / 2, cy = Double(height) / 2
            let r = Int(radius.rounded(.up))
            for y in max(0, Int(cy) - r)...min(height - 1, Int(cy) + r) {
                for x in max(0, Int(cx) - r)...min(width - 1, Int(cx) + r) {
                    let dx = Double(x) + 0.5 - cx, dy = Double(y) + 0.5 - cy
                    if dx * dx + dy * dy <= radius * radius { spot.add(luma[y * bytesPerRow + x]) }
                }
            }
        }

        return MeterFrame(spot: spot.reading(cameraEV100: cameraEV),
                          cells: cells.map { $0.reading(cameraEV100: cameraEV) },
                          exposureAtLimit: exposure.atLimit,
                          exposure: exposure,
                          spotCode: spot.count > 0 ? Double(spot.codeSum) / Double(spot.count) : nil,
                          frameCode: whole.count > 0 ? Double(whole.codeSum) / Double(whole.count) : nil,
                          referenceCode: window.count > 0 ? Double(window.codeSum) / Double(window.count) : nil)
    }
}
