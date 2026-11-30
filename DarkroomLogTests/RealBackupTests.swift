import Testing
import Foundation
import SwiftData
@testable import DarkroomLog

/// Regression on the owner's real v2 backup (spec §16). The file holds personal data and photos
/// and is never part of the repo: its path comes from `DARKROOM_BACKUP_FIXTURE`; without it the
/// test is skipped.
@MainActor
struct RealBackupTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DARKROOM_BACKUP_FIXTURE"] != nil,
                   "DARKROOM_BACKUP_FIXTURE is not set"))
    func ownersBackupRestoresAndRoundTrips() throws {
        let path = try #require(ProcessInfo.processInfo.environment["DARKROOM_BACKUP_FIXTURE"])
        let source = try BackupManager.decode(Data(contentsOf: URL(fileURLWithPath: path)))
        #expect(source.version == 2)

        let first = try makeTestContext()
        try BackupManager.restore(source, context: first)
        try expectOwnersData(first, source: source)

        let exported = try BackupManager.exportData(
            sessions: all(Session.self, in: first),
            equipment: all(Equipment.self, in: first),
            filmRolls: all(FilmRoll.self, in: first),
            chemBatches: all(ChemBatch.self, in: first)
        )
        let v3 = try BackupManager.decode(exported)
        #expect(v3.version == 3)
        let second = try makeTestContext()
        try BackupManager.restore(v3, context: second)
        try expectOwnersData(second, source: source)
    }

    /// Spec §16 "upgrade from v1.10": the owner's data in the shape v1.10 stored it, then the
    /// three v1.11 launch migrations. Goes around `restore`, which does its own conversions.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["DARKROOM_BACKUP_FIXTURE"] != nil,
                   "DARKROOM_BACKUP_FIXTURE is not set"))
    func ownersV110StoreSurvivesLaunchMigrations() throws {
        let path = try #require(ProcessInfo.processInfo.environment["DARKROOM_BACKUP_FIXTURE"])
        let source = try BackupManager.decode(Data(contentsOf: URL(fileURLWithPath: path)))
        #expect(source.version == 2)

        let context = try makeTestContext()
        try insertAsV110(source, into: context)
        #expect(try all(FrameGroup.self, in: context).isEmpty)
        #expect(try all(Print.self, in: context).allSatisfy { $0.paper.isEmpty })

        let defaults = makeTestDefaults()
        runLaunchMigrations(context, defaults: defaults)
        for key in ["didDedupeEquipmentV111", "didCopySessionPaperToPrintsV111", "didMoveRollLensToFramesV111"] {
            #expect(defaults.bool(forKey: key))
        }
        try expectMigratedOwnersData(context, source: source)

        // Second run with the flags unset, so every migration body really runs again:
        // its data condition alone must keep it from changing anything.
        let before = try snapshot(context)
        runLaunchMigrations(context, defaults: makeTestDefaults())
        let after = try snapshot(context)
        // Compare by counts only, so a failure message never prints the owner's data.
        let sizeChange = after.count - before.count
        let changedLines = Set(after).symmetricDifference(Set(before)).count
        #expect(sizeChange == 0)
        #expect(changedLines == 0)
        #expect(!context.hasChanges)
        try expectMigratedOwnersData(context, source: source)
    }

    private func runLaunchMigrations(_ context: ModelContext, defaults: UserDefaults) {
        migrateDedupeEquipment(context: context, defaults: defaults)
        migrateSessionPaperToPrints(context: context, defaults: defaults)
        migrateRollLensToFrames(context: context, defaults: defaults)
    }

    /// v1.10 store: roll-level `lens`, no frame records, prints without their own paper,
    /// equipment as stored (not deduplicated), dev steps with their stored `order`.
    private func insertAsV110(_ backup: BackupData, into context: ModelContext) throws {
        for rec in backup.equipment {
            context.insert(Equipment(name: rec.name, category: rec.category))
        }
        var rollMap: [UUID: FilmRoll] = [:]
        for rec in backup.filmRolls {
            let roll = FilmRoll(name: rec.name, filmType: rec.filmType, film: rec.film,
                                camera: rec.camera, lens: rec.lens,
                                developer: rec.developer, notes: rec.notes)
            roll.id = rec.id
            roll.date = rec.date
            roll.statusRaw = rec.statusRaw ?? FilmRollStatus.done.rawValue
            roll.loadedAt = rec.loadedAt
            roll.exposedAt = rec.exposedAt
            roll.developingAt = rec.developingAt
            roll.developedAt = rec.developedAt
            roll.doneAt = rec.doneAt
            context.insert(roll)
            for s in rec.devSteps ?? [] {
                let step = FilmDevStep(name: s.name, seconds: s.seconds, order: s.order)
                step.agitationEnabled = s.agitationEnabled ?? false
                step.agitationInitialSeconds = s.agitationInitialSeconds ?? 0
                step.agitationIntervalSeconds = s.agitationIntervalSeconds ?? 30
                step.agitationDurationSeconds = s.agitationDurationSeconds ?? 10
                context.insert(step)
                roll.devSteps.append(step)
            }
            rollMap[rec.id] = roll
        }
        for sRec in backup.sessions {
            let session = Session(name: sRec.name, enlarger: sRec.enlarger, lens: sRec.lens,
                                  paper: sRec.paper, developer: sRec.developer, comment: sRec.comment)
            session.id = sRec.id
            session.date = sRec.date
            context.insert(session)
            for pRec in sRec.prints {
                let p = Print(notes: pRec.notes)   // `paper` keeps its default "", as in v1.10
                p.id = pRec.id
                p.name = pRec.name
                p.exposureSeconds = pRec.exposureSeconds
                p.exposureTimesData = pRec.exposureTimesData
                p.exposureTimes = pRec.exposureTimesData.split(separator: ",").compactMap { Int($0) }
                p.aperture = pRec.aperture
                p.rating = pRec.rating
                p.createdAt = pRec.createdAt
                p.photoData = pRec.photoData
                p.session = session
                if let rollId = pRec.filmRollId { p.filmRoll = rollMap[rollId] }
                context.insert(p)
                session.prints.append(p)
            }
        }
        for rec in backup.chemBatches ?? [] {
            let batch = ChemBatch(name: rec.name, notes: rec.notes, mixedOn: rec.mixedOn,
                                  maxUnits: rec.maxUnits, expiryMonths: rec.expiryMonths)
            batch.usedUnits = rec.usedUnits
            batch.createdAt = rec.createdAt
            context.insert(batch)
        }
        try context.save()
    }

    /// The §16 numbers after the launch migrations (no step renumbering on this path).
    private func expectMigratedOwnersData(_ context: ModelContext, source: BackupData) throws {
        let sessions = try all(Session.self, in: context)
        let prints = try all(Print.self, in: context)
        let rolls = try all(FilmRoll.self, in: context)
        #expect(sessions.count == 17)
        #expect(prints.count == 52)
        #expect(prints.filter { $0.photoData != nil }.count == 21)
        #expect(prints.filter { $0.filmRoll != nil }.count == 49)
        #expect(rolls.count == 48)
        #expect(try all(ChemBatch.self, in: context).count == 2)

        let equipment = try all(Equipment.self, in: context)
        #expect(equipment.count == 60)
        let perCategory = Dictionary(grouping: equipment, by: \.category).mapValues(\.count)
        #expect(perCategory == ["lens": 11, "enlarger": 1, "paper": 6, "developer": 15, "camera": 8, "filmStock": 19])
        for (_, items) in Dictionary(grouping: equipment, by: \.category) {
            #expect(Set(items.map { EquipmentStore.normalized($0.name) }).count == items.count)
        }

        // Frames: each of the 47 rolls with a lens has exactly one "all frames" record with it.
        #expect(try all(FrameGroup.self, in: context).count == 47)
        #expect(rolls.filter { $0.frameGroups.count == 1 }.count == 47)
        #expect(rolls.allSatisfy { $0.lens.isEmpty })
        for rec in source.filmRolls {
            let roll = try #require(rolls.first { $0.id == rec.id })
            #expect(roll.frameGroups.map(\.lens) == (rec.lens.isEmpty ? [] : [rec.lens]))
            #expect(roll.frameGroups.allSatisfy { $0.isAllFrames })
            #expect(roll.devSteps.count == (rec.devSteps ?? []).count)
        }

        // Prints: the session's paper, same session and roll link.
        #expect(prints.filter { $0.session != nil && $0.paper == $0.session?.paper }.count == 52)
        for sRec in source.sessions {
            for pRec in sRec.prints {
                let p = try #require(prints.first { $0.id == pRec.id })
                #expect(p.session?.id == sRec.id)
                #expect(p.filmRoll?.id == pRec.filmRollId)
            }
        }
    }

    /// Every field the three migrations can touch, one line per record.
    private func snapshot(_ context: ModelContext) throws -> [String] {
        let equipment = try all(Equipment.self, in: context).map { "e|\($0.category)|\($0.name)" }
        let rolls = try all(FilmRoll.self, in: context).map { r in
            "r|\(r.id)|\(r.lens)|" + r.sortedFrameGroups.map {
                "\(String(describing: $0.fromFrame))-\(String(describing: $0.toFrame))-\($0.lens)-\($0.filter)-\($0.notes)"
            }.joined(separator: ",")
        }
        let prints = try all(Print.self, in: context).map {
            "p|\($0.id)|\($0.paper)|\(String(describing: $0.session?.id))|\(String(describing: $0.filmRoll?.id))"
        }
        let sessions = try all(Session.self, in: context).map { "s|\($0.id)|\($0.paper)" }
        let groupCount = try all(FrameGroup.self, in: context).count
        return (equipment + rolls + prints + sessions + ["frames|\(groupCount)"]).sorted()
    }

    private func all<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws -> [T] {
        try context.fetch(FetchDescriptor<T>())
    }

    /// The §16 numbers, checked against the original v2 records.
    private func expectOwnersData(_ context: ModelContext, source: BackupData) throws {
        let sessions = try all(Session.self, in: context)
        let prints = try all(Print.self, in: context)
        let rolls = try all(FilmRoll.self, in: context)
        #expect(sessions.count == 17)
        #expect(prints.count == 52)
        #expect(prints.filter { $0.photoData != nil }.count == 21)
        #expect(prints.filter { $0.filmRoll != nil }.count == 49)
        #expect(rolls.count == 48)
        #expect(try all(ChemBatch.self, in: context).count == 2)

        let equipment = try all(Equipment.self, in: context)
        #expect(equipment.count == 60)
        let perCategory = Dictionary(grouping: equipment, by: \.category).mapValues(\.count)
        #expect(perCategory == ["lens": 11, "enlarger": 1, "paper": 6, "developer": 15, "camera": 8, "filmStock": 19])
        for (_, items) in Dictionary(grouping: equipment, by: \.category) {
            #expect(Set(items.map { EquipmentStore.normalized($0.name) }).count == items.count)
        }

        // Frames: every roll that had a lens has exactly one "all frames" record with it.
        let groups = try all(FrameGroup.self, in: context)
        #expect(groups.count == 47)
        #expect(groups.allSatisfy { $0.isAllFrames })
        #expect(rolls.allSatisfy { $0.lens.isEmpty })
        #expect(source.filmRolls.filter { !$0.lens.isEmpty }.count == 47)
        for rec in source.filmRolls {
            let roll = try #require(rolls.first { $0.id == rec.id })
            #expect(roll.statusRaw == rec.statusRaw)
            #expect(roll.frameGroups.map(\.lens) == (rec.lens.isEmpty ? [] : [rec.lens]))
            #expect(roll.frameGroups.allSatisfy { $0.isAllFrames })

            // Dev steps and agitation unchanged, numbered 0…n−1.
            let steps = roll.sortedDevSteps
            #expect(steps.map(\.order) == Array(0..<steps.count))
            #expect(steps.map(stepKey) == (rec.devSteps ?? []).map(stepKey))
        }
        #expect(rolls.filter { !$0.devSteps.isEmpty }.count == 23)

        // Prints: session paper copied, same roll link, same photo bytes.
        #expect(prints.filter { $0.session != nil && $0.paper == $0.session?.paper }.count == 52)
        for sRec in source.sessions {
            for pRec in sRec.prints {
                let p = try #require(prints.first { $0.id == pRec.id })
                #expect(p.session?.id == sRec.id)
                #expect(p.filmRoll?.id == pRec.filmRollId)
                #expect(p.photoData == pRec.photoData)
            }
        }
    }

    private func stepKey(_ s: FilmDevStep) -> String {
        "\(s.name)|\(s.seconds)|\(s.agitationEnabled)|\(s.agitationInitialSeconds)|\(s.agitationIntervalSeconds)|\(s.agitationDurationSeconds)"
    }

    private func stepKey(_ r: FilmDevStepRecord) -> String {
        "\(r.name)|\(r.seconds)|\(r.agitationEnabled ?? false)|\(r.agitationInitialSeconds ?? 0)|\(r.agitationIntervalSeconds ?? 30)|\(r.agitationDurationSeconds ?? 10)"
    }
}
