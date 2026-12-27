import Foundation
import SwiftData

private func joinSummary(_ parts: [String]) -> String {
    parts.filter { !$0.isEmpty }.joined(separator: " · ")
}

extension Session {
    /// A new, un-inserted session without prints; the date is now.
    func duplicated() -> Session {
        Session(name: String(localized: "\(name) copy"), enlarger: enlarger, lens: lens,
                paper: paper, developer: developer, comment: comment)
    }

    var copySummary: String {
        joinSummary([name, date.formatted(date: .abbreviated, time: .omitted),
                     enlarger, lens, paper, developer])
    }
}

extension Print {
    /// A new, un-inserted print: no photo, `session` left nil for the caller to attach.
    func duplicated() -> Print {
        let c = Print(exposureTimes: exposureTimes, notes: notes)
        c.name = name
        c.aperture = aperture
        c.paper = paper
        c.rating = rating
        c.filmRoll = filmRoll
        return c
    }

    var copySummary: String {
        joinSummary([name, formatExposures(exposureTimes), aperture, paper])
    }
}

extension FilmRoll {
    /// A new, un-inserted roll with copied dev steps attached (order 0…n−1); status Loaded, date now.
    func duplicated() -> FilmRoll {
        let c = FilmRoll(filmType: filmType, film: film, camera: camera, developer: developer)
        for (i, step) in sortedDevSteps.enumerated() {
            let s = step.copy()
            s.order = i
            c.devSteps.append(s)
        }
        return c
    }

    var copySummary: String {
        joinSummary([displayLabel, film, camera, developer])
    }
}

extension ChemBatch {
    /// A new, un-inserted batch mixed today with nothing used.
    func duplicated() -> ChemBatch {
        ChemBatch(name: name, notes: notes, mixedOn: Date(),
                  maxUnits: maxUnits, expiryMonths: expiryMonths)
    }

    var copySummary: String {
        joinSummary([name, String(localized: "\(usedUnits)/\(maxUnits) rolls")])
    }
}

extension FrameGroup {
    func duplicated() -> FrameGroup {
        FrameGroup(fromFrame: fromFrame, toFrame: toFrame, lens: lens, filter: filter, notes: notes)
    }
}

/// FilmRoll has no inverse relationship to Print, so deleting a roll would leave
/// `Print.filmRoll` pointing at a deleted object. Null those links first.
@MainActor
func deleteRoll(_ roll: FilmRoll, context: ModelContext) {
    let allPrints = (try? context.fetch(FetchDescriptor<Print>())) ?? []
    for p in allPrints where p.filmRoll?.id == roll.id { p.filmRoll = nil }
    context.delete(roll)
}
