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
