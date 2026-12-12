import CoreGraphics
import Foundation

/// One metered area: the spot circle or a hex cell.
nonisolated struct CellReading: Sendable, Equatable {
    /// EV at ISO 100, without the user's calibration. Always finite.
    let ev100: Double
    /// Mean linear luminance, 0…1.
    let luminance: Double
    let clippedHigh: Bool
    let clippedLow: Bool
}

/// What a zone cell shows: whole stops from the reference, or out of the frame's range.
nonisolated enum ZoneValue: Equatable, Sendable {
    case step(Int), over, under
}

nonisolated struct ZoneCounts: Equatable {
    let under: Int
    /// Ascending by step, non-zero counts only.
    let steps: [(step: Int, count: Int)]
    let over: Int

    static func == (a: ZoneCounts, b: ZoneCounts) -> Bool {
        a.under == b.under && a.over == b.over
            && a.steps.map(\.step) == b.steps.map(\.step)
            && a.steps.map(\.count) == b.steps.map(\.count)
    }
}

/// 37 pointy-top hexagons (centre + 3 rings) laid over the round preview.
/// Coordinates are in units of the preview radius: (-1…1, -1…1), y down.
nonisolated enum HexGrid {
    /// Circumradius of one cell.
    static let cellRadius: CGFloat = 0.19

    static let centers: [CGPoint] = {
        func point(q: Int, r: Int) -> CGPoint {
            CGPoint(x: cellRadius * 3.0.squareRoot() * (CGFloat(q) + CGFloat(r) / 2),
                    y: cellRadius * 1.5 * CGFloat(r))
        }
        let directions = [(1, 0), (0, 1), (-1, 1), (-1, 0), (0, -1), (1, -1)]
        var result = [point(q: 0, r: 0)]
        for ring in 1...3 {
            var q = ring, r = -ring          // start at one corner, walk the six sides
            for side in 0..<6 {
                for _ in 0..<ring {
                    result.append(point(q: q, r: r))
                    q += directions[(side + 1) % 6].0
                    r += directions[(side + 1) % 6].1
                }
            }
        }
        return result
    }()

    /// The cell a point belongs to: the nearest centre. `nil` outside the preview circle.
    static func cellIndex(at p: CGPoint) -> Int? {
        guard p.x * p.x + p.y * p.y <= 1 else { return nil }
        var best = 0
        var bestDistance = CGFloat.infinity
        for (i, c) in centers.enumerated() {
            let d = (c.x - p.x) * (c.x - p.x) + (c.y - p.y) * (c.y - p.y)
            if d < bestDistance { bestDistance = d; best = i }
        }
        return best
    }
}

nonisolated enum MeterZones {
    static func values(cells: [CellReading], referenceEV100: Double) -> [ZoneValue] {
        cells.map { cell in
            if cell.clippedHigh { return .over }
            if cell.clippedLow { return .under }
            return .step(Int((cell.ev100 - referenceEV100).rounded(.toNearestOrAwayFromZero)))
        }
    }

    static func counts(_ values: [ZoneValue]) -> ZoneCounts {
        var under = 0, over = 0
        var steps: [Int: Int] = [:]
        for value in values {
            switch value {
            case .under: under += 1
            case .over: over += 1
            case .step(let s): steps[s, default: 0] += 1
            }
        }
        return ZoneCounts(under: under,
                          steps: steps.keys.sorted().map { (step: $0, count: steps[$0]!) },
                          over: over)
    }
}
