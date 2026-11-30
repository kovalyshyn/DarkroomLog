import Testing
import Foundation
import SwiftData
@testable import DarkroomLog

@MainActor
struct BackupTests {
    private struct Boom: Error {}

    /// Whole seconds: the ISO-8601 date strategy keeps no fractions.
    private static let t0 = Date(timeIntervalSince1970: 1_767_000_000)

    /// A v2 backup as v1.10 wrote it: roll-level lens, no frame records, no print paper,
    /// a duplicate developer name and two dev steps sharing `order: 1`.
    private static let v2Sample = """
    {
      "version": 2,
      "exportedAt": "2026-11-01T10:00:00Z",
      "equipment": [
        {"name": "D-76", "category": "developer"},
        {"name": " d-76 ", "category": "developer"},
        {"name": "Rodinal", "category": "developer"},
        {"name": "D-76", "category": "paper"},
        {"name": "50mm", "category": "lens"}
      ],
      "filmRolls": [
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "name": "Roll A", "date": "2026-10-01T09:00:00Z", "filmType": "135",
          "film": "HP5", "camera": "FM2", "lens": "50mm", "developer": "D-76", "notes": "",
          "devSteps": [
            {"name": "Dev", "seconds": 600, "order": 1, "agitationEnabled": true,
             "agitationInitialSeconds": 30, "agitationIntervalSeconds": 60, "agitationDurationSeconds": 10},
            {"name": "Stop", "seconds": 30, "order": 1, "agitationEnabled": false,
             "agitationInitialSeconds": 0, "agitationIntervalSeconds": 30, "agitationDurationSeconds": 10},
            {"name": "Fix", "seconds": 300, "order": 4, "agitationEnabled": false,
             "agitationInitialSeconds": 0, "agitationIntervalSeconds": 30, "agitationDurationSeconds": 10}
          ],
          "statusRaw": "developed",
          "loadedAt": "2026-10-01T09:00:00Z",
          "developedAt": "2026-10-05T18:00:00Z"
        },
        {
          "id": "22222222-2222-2222-2222-222222222222",
          "name": "Roll B", "date": "2026-10-02T09:00:00Z", "filmType": "120",
          "film": "Delta 100", "camera": "RB67", "lens": "", "developer": "", "notes": "",
          "devSteps": [], "statusRaw": "loaded", "loadedAt": "2026-10-02T09:00:00Z"
        }
      ],
      "sessions": [
        {
          "id": "33333333-3333-3333-3333-333333333333",
          "name": "S1", "date": "2026-10-10T20:00:00Z", "enlarger": "Durst", "lens": "Rodagon 50",
          "paper": "MGIV", "developer": "Dektol", "comment": "",
          "prints": [
            {"id": "44444444-4444-4444-4444-444444444444", "name": "P1", "exposureSeconds": 12,
             "exposureTimesData": "12,4", "aperture": "f/8", "notes": "", "rating": 2,
             "createdAt": "2026-10-10T20:30:00Z", "filmRollId": "11111111-1111-1111-1111-111111111111"}
          ]
        }
      ],
      "chemBatches": [
        {"name": "Dektol", "notes": "", "mixedOn": "2026-10-10T00:00:00Z", "maxUnits": 20,
         "usedUnits": 3, "expiryMonths": 6, "createdAt": "2026-10-10T00:00:00Z"}
      ]
    }
    """

    /// A pre-v1.8 backup: no roll status fields, steps without agitation, no chemistry.
    private static let pre18Sample = """
    {
      "version": 1,
      "exportedAt": "2025-03-01T10:00:00Z",
      "equipment": [],
      "filmRolls": [
        {"id": "55555555-5555-5555-5555-555555555555", "name": "Old roll",
         "date": "2025-02-01T12:00:00Z", "filmType": "135", "film": "Tri-X", "camera": "",
         "lens": "", "developer": "", "notes": "",
         "devSteps": [{"name": "Dev", "seconds": 420, "order": 0}]}
      ],
      "sessions": []
    }
    """

    /// A v3 file whose roll has a lens summary but an empty `frameGroups`, and whose print has empty paper.
    private static let v3EmptyFieldsSample = """
    {
      "version": 3,
      "exportedAt": "2026-11-30T10:00:00Z",
      "equipment": [],
      "filmRolls": [
        {"id": "66666666-6666-6666-6666-666666666666", "name": "R", "date": "2026-11-01T12:00:00Z",
         "filmType": "135", "film": "", "camera": "", "lens": "50mm", "developer": "", "notes": "",
         "frameGroups": [], "statusRaw": "loaded", "loadedAt": "2026-11-01T12:00:00Z"}
      ],
      "sessions": [
        {"id": "77777777-7777-7777-7777-777777777777", "name": "S", "date": "2026-11-02T20:00:00Z",
         "enlarger": "", "lens": "", "paper": "MGIV", "developer": "", "comment": "",
         "prints": [
           {"id": "88888888-8888-8888-8888-888888888888", "name": "", "exposureSeconds": 10,
            "exposureTimesData": "10", "aperture": "", "notes": "", "rating": 0,
            "createdAt": "2026-11-02T20:10:00Z", "paper": ""}
         ]}
      ]
    }
    """

    // MARK: - Helpers

    private func all<T: PersistentModel>(_ type: T.Type, in context: ModelContext) throws -> [T] {
        try context.fetch(FetchDescriptor<T>())
    }

    private func restored(_ json: String) throws -> ModelContext {
        let context = try makeTestContext()
        try BackupManager.restore(BackupManager.decode(Data(json.utf8)), context: context)
        return context
    }

    private func tempFile(_ contents: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DarkroomLogTests-\(UUID().uuidString).json")
        try Data(contents.utf8).write(to: url)
        return url
    }

    /// The user's saved data that a failed restore must leave untouched.
    private func seedExisting(_ context: ModelContext) throws {
        let s = Session(name: "Mine", paper: "Foma")
        context.insert(s)
        let p = Print(exposureTimes: [10])
        p.paper = "Foma"
        p.photoData = Data([9, 9, 9])
        p.session = s
        context.insert(p)
        let r = FilmRoll(name: "My roll")
        context.insert(r)
        let step = FilmDevStep(name: "Dev", seconds: 420, order: 0)
        context.insert(step)
        r.devSteps.append(step)
        let g = FrameGroup(lens: "35mm")
        context.insert(g)
        r.frameGroups.append(g)
        context.insert(Equipment(name: "Leica", equipmentType: .camera))
        context.insert(ChemBatch(name: "Rodinal"))
        try context.save()
    }

    private func expectExistingIntact(_ context: ModelContext) throws {
        let sessions = try all(Session.self, in: context)
        #expect(sessions.map(\.name) == ["Mine"])
        #expect(sessions.first?.prints.count == 1)
        let prints = try all(Print.self, in: context)
        #expect(prints.count == 1)
        #expect(prints.first?.photoData == Data([9, 9, 9]))
        let rolls = try all(FilmRoll.self, in: context)
        #expect(rolls.map(\.name) == ["My roll"])
        #expect(rolls.first?.devSteps.count == 1)
        #expect(rolls.first?.frameGroups.map(\.lens) == ["35mm"])
        #expect(try all(FilmDevStep.self, in: context).count == 1)
        #expect(try all(FrameGroup.self, in: context).count == 1)
        #expect(try all(Equipment.self, in: context).map(\.name) == ["Leica"])
        #expect(try all(ChemBatch.self, in: context).map(\.name) == ["Rodinal"])
        #expect(!context.hasChanges)
    }

    private func fields(_ r: FilmRoll) -> [String] {
        [r.id.uuidString, r.name, "\(r.date)", r.filmType, r.film, r.camera, r.lens, r.developer,
         r.notes, r.statusRaw, "\(String(describing: r.loadedAt))", "\(String(describing: r.exposedAt))",
         "\(String(describing: r.developingAt))", "\(String(describing: r.developedAt))",
         "\(String(describing: r.doneAt))"]
        + r.sortedFrameGroups.map {
            "frames \(String(describing: $0.fromFrame)) \(String(describing: $0.toFrame)) \($0.lens) \($0.filter) \($0.notes)"
        }
        + r.sortedDevSteps.map {
            "step \($0.order) \($0.name) \($0.seconds) \($0.agitationEnabled) \($0.agitationInitialSeconds) \($0.agitationIntervalSeconds) \($0.agitationDurationSeconds)"
        }
    }

    /// `exposureTimesData` is left out: a legacy CSV mirror that export rebuilds from `exposureTimes`.
    private func fields(_ p: Print) -> [String] {
        [p.id.uuidString, p.name, "\(p.exposureSeconds)", "\(p.exposureTimes)", p.aperture, p.paper,
         p.notes, "\(p.rating)", "\(p.createdAt)", "\(String(describing: p.photoData))",
         "\(String(describing: p.session?.id))", "\(String(describing: p.filmRoll?.id))"]
    }

    private func fields(_ s: Session) -> [String] {
        [s.id.uuidString, s.name, "\(s.date)", s.enlarger, s.lens, s.paper, s.developer, s.comment]
        + s.prints.map(\.id.uuidString).sorted()
    }

    private func fields(_ c: ChemBatch) -> [String] {
        [c.name, c.notes, "\(c.mixedOn)", "\(c.maxUnits)", "\(c.usedUnits)", "\(c.expiryMonths)", "\(c.createdAt)"]
    }

    private func equipmentKeys(_ context: ModelContext) throws -> [String] {
        try all(Equipment.self, in: context).map { "\($0.category)/\($0.name)" }.sorted()
    }

    // MARK: - Round trip

    @Test func roundTripV3() throws {
        let t0 = Self.t0
        let source = try makeTestContext()

        let roll = FilmRoll(name: "Roll A", filmType: "120", film: "HP5", camera: "RB67",
                            developer: "D-76", notes: "pushed")
        roll.date = t0
        roll.loadedAt = t0
        roll.exposedAt = t0.addingTimeInterval(3600)
        roll.setStatus(.developed, at: t0.addingTimeInterval(7200))
        source.insert(roll)
        for g in [FrameGroup(fromFrame: 1, toFrame: 2, lens: "50mm", filter: "Yellow", notes: "sky"),
                  FrameGroup(fromFrame: 3, toFrame: 10, lens: "80mm")] {
            source.insert(g)
            roll.frameGroups.append(g)
        }
        let step = FilmDevStep(name: "Dev", seconds: 540, order: 0)
        step.agitationEnabled = true
        step.agitationInitialSeconds = 30
        step.agitationIntervalSeconds = 60
        step.agitationDurationSeconds = 5
        source.insert(step)
        roll.devSteps.append(step)

        let bareRoll = FilmRoll(name: "Roll B")
        bareRoll.date = t0
        bareRoll.loadedAt = t0
        source.insert(bareRoll)

        let chem = ChemBatch(name: "Dektol", notes: "1+2", mixedOn: t0, maxUnits: 12, expiryMonths: 3)
        chem.usedUnits = 4
        chem.createdAt = t0
        source.insert(chem)

        source.insert(Equipment(name: "Yellow", equipmentType: .filter))
        source.insert(Equipment(name: "50mm", equipmentType: .lens))

        let session = Session(name: "S1", enlarger: "Durst", lens: "Rodagon", paper: "MGIV",
                              developer: "Dektol", comment: "test strips")
        session.date = t0
        source.insert(session)

        let photo = Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0xFF])
        let p1 = Print(exposureTimes: [12, 4], notes: "dodge sky")
        p1.name = "P1"
        p1.aperture = "f/8"
        p1.paper = "Ilford Warmtone"
        p1.rating = 3
        p1.createdAt = t0
        p1.photoData = photo
        p1.session = session
        p1.filmRoll = roll
        source.insert(p1)
        let p2 = Print(exposureTimes: [20])
        p2.name = "P2"
        p2.paper = ""
        p2.createdAt = t0.addingTimeInterval(60)
        p2.session = session
        source.insert(p2)
        try source.save()

        let data = try BackupManager.exportData(
            sessions: all(Session.self, in: source),
            equipment: all(Equipment.self, in: source),
            filmRolls: all(FilmRoll.self, in: source),
            chemBatches: all(ChemBatch.self, in: source)
        )
        let target = try makeTestContext()
        try BackupManager.restore(BackupManager.decode(data), context: target)

        let rolls = try all(FilmRoll.self, in: target)
        #expect(rolls.count == 2)
        for original in [roll, bareRoll] {
            let copy = try #require(rolls.first { $0.id == original.id })
            #expect(fields(copy) == fields(original))
        }
        let restoredRoll = try #require(rolls.first { $0.id == roll.id })
        #expect(restoredRoll.frameGroups.count == 2)
        #expect(restoredRoll.lens == "")

        let sessions = try all(Session.self, in: target)
        #expect(sessions.count == 1)
        #expect(sessions.first.map(fields) == fields(session))

        let prints = try all(Print.self, in: target)
        #expect(prints.count == 2)
        for original in [p1, p2] {
            let copy = try #require(prints.first { $0.id == original.id })
            #expect(fields(copy) == fields(original))
        }
        #expect(prints.first { $0.id == p1.id }?.photoData == photo)
        #expect(prints.first { $0.id == p2.id }?.paper == "")

        let batches = try all(ChemBatch.self, in: target)
        #expect(batches.map(fields) == [fields(chem)])
        #expect(try equipmentKeys(target) == equipmentKeys(source))
    }

    @Test func v3ReadableShape() throws {
        let context = try makeTestContext()
        let roll = FilmRoll(name: "R")
        context.insert(roll)
        for (from, lens) in [(1, "50mm"), (3, "35mm"), (5, "50mm")] {
            let g = FrameGroup(fromFrame: from, toFrame: from + 1, lens: lens)
            context.insert(g)
            roll.frameGroups.append(g)
        }
        try context.save()

        let data = try BackupManager.exportData(sessions: [], equipment: [], filmRolls: [roll])
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["version"] as? Int == 3)
        let rolls = try #require(json["filmRolls"] as? [[String: Any]])
        #expect(rolls[0]["lens"] as? String == "50mm, 35mm")
        #expect((rolls[0]["frameGroups"] as? [[String: Any]])?.count == 3)
        #expect(!String(decoding: data, as: UTF8.self).contains("\n"))
    }

    @Test func legacyLensWithoutFramesRoundTrips() throws {
        // A roll the lens→frames migration has not reached yet: legacy lens, no frame records.
        let source = try makeTestContext()
        let roll = FilmRoll(name: "Legacy")
        roll.lens = "50mm"
        source.insert(roll)
        try source.save()

        let backup = try BackupManager.decode(
            BackupManager.exportData(sessions: [], equipment: [], filmRolls: [roll]))
        let rec = try #require(backup.filmRolls.first)
        #expect(rec.lens == "50mm")
        #expect(rec.frameGroups == nil)

        let target = try makeTestContext()
        try BackupManager.restore(backup, context: target)
        let restored = try #require(all(FilmRoll.self, in: target).first)
        #expect(restored.frameGroups.count == 1)
        #expect(restored.frameGroups.first?.isAllFrames == true)
        #expect(restored.frameGroups.first?.lens == "50mm")
        #expect(restored.lens == "")
    }

    // MARK: - Older formats

    @Test func restoreV2ConvertsLens() throws {
        let context = try restored(Self.v2Sample)
        let rolls = try all(FilmRoll.self, in: context)
        let a = try #require(rolls.first { $0.name == "Roll A" })
        #expect(a.frameGroups.count == 1)
        #expect(a.frameGroups.first?.isAllFrames == true)
        #expect(a.frameGroups.first?.lens == "50mm")
        #expect(a.lens == "")
        let b = try #require(rolls.first { $0.name == "Roll B" })
        #expect(b.frameGroups.isEmpty)
        #expect(b.lens == "")
        #expect(try all(FrameGroup.self, in: context).count == 1)
    }

    @Test func restoreV2CopiesSessionPaper() throws {
        let context = try restored(Self.v2Sample)
        let print = try #require(all(Print.self, in: context).first)
        #expect(print.paper == "MGIV")
        #expect(print.filmRoll?.name == "Roll A")
    }

    @Test func restoreV2DedupesEquipment() throws {
        let context = try restored(Self.v2Sample)
        #expect(try equipmentKeys(context) == ["developer/D-76", "developer/Rodinal", "lens/50mm", "paper/D-76"])
    }

    @Test func restoreRenumbersDuplicateStepOrders() throws {
        let context = try restored(Self.v2Sample)
        let roll = try #require(all(FilmRoll.self, in: context).first { $0.name == "Roll A" })
        let steps = roll.sortedDevSteps
        #expect(steps.map(\.name) == ["Dev", "Stop", "Fix"])
        #expect(steps.map(\.order) == [0, 1, 2])
        #expect(steps[0].agitationEnabled)
        #expect(steps[0].agitationInitialSeconds == 30)
        #expect(steps[0].agitationIntervalSeconds == 60)
    }

    @Test func restorePre18MarksDone() throws {
        let context = try restored(Self.pre18Sample)
        let roll = try #require(all(FilmRoll.self, in: context).first)
        #expect(roll.rollStatus == .done)
        #expect(roll.doneAt == roll.date)
        #expect(roll.date == ISO8601DateFormatter().date(from: "2025-02-01T12:00:00Z"))
        #expect(roll.loadedAt == nil)
        let step = try #require(roll.devSteps.first)
        #expect(!step.agitationEnabled)
        #expect(step.agitationIntervalSeconds == 30)
        #expect(try all(ChemBatch.self, in: context).isEmpty)
    }

    @Test func restoreV3UsesFieldsAsIs() throws {
        let context = try restored(Self.v3EmptyFieldsSample)
        let roll = try #require(all(FilmRoll.self, in: context).first)
        #expect(roll.frameGroups.isEmpty)
        #expect(roll.lens == "")
        let print = try #require(all(Print.self, in: context).first)
        #expect(print.paper == "")
        #expect(print.session?.paper == "MGIV")
    }

    // MARK: - Failures leave existing data

    @Test func newerVersionRejected() throws {
        #expect(BackupError.newerVersion(4).errorDescription
                == "This backup was created by a newer version of DarkroomLog.")

        let context = try makeTestContext()
        try seedExisting(context)
        let url = try tempFile(Self.v2Sample.replacingOccurrences(of: "\"version\": 2", with: "\"version\": 4"))
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(throws: BackupError.newerVersion(4)) {
            try BackupManager.restore(from: url, context: context)
        }
        try expectExistingIntact(context)

        // A newer file that no longer fits these structs still reports its version.
        #expect(throws: BackupError.newerVersion(4)) {
            try BackupManager.decode(Data(#"{"version": 4}"#.utf8))
        }
    }

    @Test func corruptFileLeavesData() throws {
        let context = try makeTestContext()
        try seedExisting(context)
        let url = try tempFile(String(Self.v2Sample.prefix(400)))
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(throws: (any Error).self) {
            try BackupManager.restore(from: url, context: context)
        }
        try expectExistingIntact(context)
    }

    @Test func failureAfterDeletesRollsBack() throws {
        let context = try makeTestContext()
        try seedExisting(context)
        let backup = try BackupManager.decode(Data(Self.v2Sample.utf8))

        var sessionsBeforeSave: [String] = []
        #expect(throws: Boom.self) {
            try BackupManager.restore(backup, context: context, beforeSave: {
                sessionsBeforeSave = try context.fetch(FetchDescriptor<Session>()).map(\.name)
                throw Boom()
            })
        }
        // The deletes and inserts really were pending when the failure hit.
        #expect(sessionsBeforeSave == ["S1"])
        try expectExistingIntact(context)
    }

    @Test func failedRestoreKeepsEditsMadeBeforeIt() throws {
        let context = try makeTestContext()
        try seedExisting(context)
        let session = try #require(all(Session.self, in: context).first)
        session.name = "Edited"   // pending, not saved yet (autosave has not run)
        #expect(context.hasChanges)
        let backup = try BackupManager.decode(Data(Self.v2Sample.utf8))

        #expect(throws: Boom.self) {
            try BackupManager.restore(backup, context: context, beforeSave: { throw Boom() })
        }
        // The rollback undid only the restore, not the edit made before it.
        #expect(try all(Session.self, in: context).map(\.name) == ["Edited"])
        #expect(try all(Print.self, in: context).count == 1)
        #expect(try all(FilmRoll.self, in: context).map(\.name) == ["My roll"])
        #expect(!context.hasChanges)
    }
}
