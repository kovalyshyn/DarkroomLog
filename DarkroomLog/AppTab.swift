import Foundation

enum AppTab: String {
    case darkroom, lightTable, chemistry

    /// Maps a stored raw value to a tab; unknown or empty values fall back to `.darkroom`.
    static func resolve(_ raw: String) -> AppTab {
        AppTab(rawValue: raw) ?? .darkroom
    }
}
