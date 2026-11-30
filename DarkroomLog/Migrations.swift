// Migration history (for reference only):
// v1.0–1.1: Session, Print, Equipment
// v1.2:     + FilmRoll, Print.filmRoll
// v1.3:     + Print.rating, Print.aperture
// v1.6:     + ChemBatch (Chemistry Tracker tab)
// v1.7:     + FilmDevStep (Film dev timer steps), TimerView progress bar
// v1.8:     + FilmRoll.statusRaw, loadedAt, exposedAt, developingAt, developedAt, doneAt
//           + FilmDevStep.agitationEnabled, agitationInitialSeconds, agitationIntervalSeconds, agitationDurationSeconds
// v1.11:    one-time data migrations (no schema change): migrateDedupeEquipment,
//           migrateSessionPaperToPrints, migrateRollLensToFrames
//
// SwiftData handles all lightweight migrations automatically
// (adding tables/columns with defaults) without an explicit plan.

import Foundation
import SwiftData

/// Runs `body` at most once per `key`. The flag is set only if `body` completes
/// without throwing, so a failed fetch/save is retried on the next launch.
func runOnce(_ key: String, defaults: UserDefaults = .standard, _ body: () throws -> Void) {
    guard !defaults.bool(forKey: key) else { return }
    do {
        try body()
        defaults.set(true, forKey: key)
    } catch {
        print("Migration \(key) failed, will retry next launch: \(error)")
    }
}

/// One-time migration: any FilmRoll with loadedAt == nil was created before v1.8
/// (or restored from a pre-v1.8 backup) and should default to Done.
///
/// Gated by `runOnce` so it runs exactly once. Running it on every launch would
/// corrupt rolls created later with a non-`.loaded` status (their loadedAt is
/// intentionally nil) by force-resetting them to Done.
func migrateLegacyRollsToDone(context: ModelContext, defaults: UserDefaults = .standard) {
    runOnce("didMigrateRollStatusV18", defaults: defaults) {
        let rolls = try context.fetch(FetchDescriptor<FilmRoll>())
        for roll in rolls where roll.loadedAt == nil {
            roll.statusRaw = FilmRollStatus.done.rawValue
            roll.doneAt = roll.date
        }
        try context.save()
    }
}

/// One-time migration: populate Print.exposureTimes (native [Int]) from the legacy
/// CSV string (exposureTimesData) or the v1.0 single exposureSeconds.
func migratePrintExposures(context: ModelContext, defaults: UserDefaults = .standard) {
    runOnce("didMigratePrintExposuresToArray", defaults: defaults) {
        let prints = try context.fetch(FetchDescriptor<Print>())
        for p in prints where p.exposureTimes.isEmpty {
            let fromCSV = p.exposureTimesData.split(separator: ",").compactMap { Int($0) }
            if !fromCSV.isEmpty {
                p.exposureTimes = fromCSV
            } else if p.exposureSeconds > 0 {
                p.exposureTimes = [p.exposureSeconds]
            }
        }
        try context.save()
    }
}

/// One-time migration: collapse duplicate equipment names (case/space-insensitive,
/// per category) left by earlier versions. Sessions, rolls and prints are untouched.
func migrateDedupeEquipment(context: ModelContext, defaults: UserDefaults = .standard) {
    runOnce("didDedupeEquipmentV111", defaults: defaults) {
        MainActor.assumeIsolated { EquipmentStore(context: context).dedupe() }
        try context.save()
    }
}

/// One-time migration: paper became a per-print property (v1.11). Copies the
/// session's paper into its prints that have none; later session edits don't touch them.
func migrateSessionPaperToPrints(context: ModelContext, defaults: UserDefaults = .standard) {
    runOnce("didCopySessionPaperToPrintsV111", defaults: defaults) {
        let prints = try context.fetch(FetchDescriptor<Print>())
        for p in prints where p.paper.isEmpty {
            if let sessionPaper = p.session?.paper, !sessionPaper.isEmpty {
                p.paper = sessionPaper
            }
        }
        try context.save()
    }
}

/// One-time migration: the roll-level lens became per-frame records (v1.11). A roll with a
/// lens and no frame records gets one "all frames" record; `roll.lens` is then cleared.
func migrateRollLensToFrames(context: ModelContext, defaults: UserDefaults = .standard) {
    runOnce("didMoveRollLensToFramesV111", defaults: defaults) {
        let rolls = try context.fetch(FetchDescriptor<FilmRoll>())
        for roll in rolls where !roll.lens.isEmpty && roll.frameGroups.isEmpty {
            let g = FrameGroup(lens: roll.lens)
            context.insert(g)
            roll.frameGroups.append(g)
            roll.lens = ""
        }
        try context.save()
    }
}
