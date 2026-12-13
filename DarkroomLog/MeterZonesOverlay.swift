import SwiftUI

/// The honeycomb: 37 hexagons over the round preview, each showing whole stops from the reference reading.
struct MeterZonesOverlay: View {
    let values: [ZoneValue]

    /// Tint is fully saturated at this many stops from the reference.
    private static let saturationStops = 5.0

    var body: some View {
        Canvas { context, size in
            let radius = min(size.width, size.height) / 2
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let cell = HexGrid.cellRadius * radius

            for (index, unit) in HexGrid.centers.enumerated() where index < values.count {
                let c = CGPoint(x: center.x + unit.x * radius, y: center.y + unit.y * radius)
                var hexagon = Path()
                for corner in 0..<6 {
                    let angle = (CGFloat(corner) * 60 - 90) * .pi / 180
                    let p = CGPoint(x: c.x + cell * cos(angle), y: c.y + cell * sin(angle))
                    if corner == 0 { hexagon.move(to: p) } else { hexagon.addLine(to: p) }
                }
                hexagon.closeSubpath()

                context.fill(hexagon, with: .color(Self.tint(for: values[index])))
                context.stroke(hexagon, with: .color(.white.opacity(0.3)), lineWidth: 0.5)

                // The centre cell holds the spot marker: its number sits smaller, below the circle.
                let isCenter = index == 0
                let label = Text(Self.label(for: values[index]))
                    .font(.system(size: cell * (isCenter ? 0.5 : 0.62), weight: .bold, design: .rounded))
                let at = isCenter ? CGPoint(x: c.x, y: c.y + cell * 0.58) : c
                // Dark copy underneath keeps the number readable on bright cells.
                context.draw(label.foregroundStyle(.black.opacity(0.7)), at: CGPoint(x: at.x + 0.8, y: at.y + 0.8))
                context.draw(label.foregroundStyle(.white), at: at)
            }
        }
        .clipShape(Circle())
        .allowsHitTesting(false)
        .accessibilityHidden(true)   // the count row below carries the same information as text
    }

    static func label(for value: ZoneValue) -> String {
        switch value {
        case .over: "+"
        case .under: "−"
        case .step(let s): s > 0 ? "+\(s)" : s < 0 ? "−\(-s)" : "0"
        }
    }

    private static func tint(for value: ZoneValue) -> Color {
        switch value {
        case .over: return Color.white.opacity(0.6)
        case .under: return Color.black.opacity(0.6)
        case .step(let s):
            let strength = min(1, Double(abs(s)) / saturationStops) * 0.55
            return s >= 0 ? Color.white.opacity(strength) : Color.black.opacity(strength)
        }
    }
}
