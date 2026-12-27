import Foundation

/// Under a minute: "45s"; from a minute: "4:30".
func formatExposure(_ seconds: Int) -> String {
    if seconds < 60 { return String(localized: "\(seconds)s") }
    return String(format: "%d:%02d", seconds / 60, seconds % 60)
}

func formatExposures(_ times: [Int]) -> String {
    times.map(formatExposure).joined(separator: " · ")
}
