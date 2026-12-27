import Foundation

extension FrameGroup {
    var isAllFrames: Bool { fromFrame == nil && toFrame == nil }

    var rangeLabel: String {
        guard let from = fromFrame, let to = toFrame else { return String(localized: "All frames") }
        return from == to ? "\(from)" : "\(from)–\(to)"
    }

    var rowTitle: String {
        var parts = [rangeLabel]
        if !lens.isEmpty { parts.append(lens) }
        parts.append(filter.isEmpty ? String(localized: "no filter") : filter)
        return parts.joined(separator: " · ")
    }
}

extension FilmRoll {
    /// "All frames" records first, then by `fromFrame`.
    var sortedFrameGroups: [FrameGroup] {
        frameGroups.sorted { a, b in
            switch (a.fromFrame, b.fromFrame) {
            case (nil, nil): return false
            case (nil, _): return true
            case (_, nil): return false
            case let (x?, y?): return x < y
            }
        }
    }

    var uniqueLenses: [String] { unique(sortedFrameGroups.map(\.lens)) }
    var uniqueFilters: [String] { unique(sortedFrameGroups.map(\.filter)) }

    private func unique(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Defaults for a new record: continue after the record with the greatest `toFrame`.
    /// With only an "All frames" record (e.g. a migrated roll), take its lens and filter
    /// and start at frame 1.
    func newFrameGroupDefaults() -> (from: Int, to: Int, lens: String, filter: String) {
        let last = frameGroups
            .filter { $0.toFrame != nil }
            .max { ($0.toFrame ?? 0) < ($1.toFrame ?? 0) }
        guard let last, let to = last.toFrame else {
            let all = frameGroups.last { $0.isAllFrames }
            return (1, 1, all?.lens ?? "", all?.filter ?? "")
        }
        let next = min(to + 1, 99)
        return (next, next, last.lens, last.filter)
    }
}
