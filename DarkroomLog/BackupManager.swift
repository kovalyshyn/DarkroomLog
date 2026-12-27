import Foundation
import SwiftData

// MARK: - Backup data structures

struct BackupData: Codable {
    let version: Int
    let exportedAt: Date
    let equipment: [EquipmentRecord]
    let filmRolls: [FilmRollRecord]
    let sessions: [SessionRecord]
    var chemBatches: [ChemBatchRecord]?
}

struct EquipmentRecord: Codable {
    let name: String
    let category: String
}

struct FilmDevStepRecord: Codable {
    let name: String
    let seconds: Int
    let order: Int
    // Optional for backward compatibility with pre-v1.8 backups that lack these keys.
    var agitationEnabled: Bool?
    var agitationInitialSeconds: Int?
    var agitationIntervalSeconds: Int?
    var agitationDurationSeconds: Int?
}

struct FrameGroupRecord: Codable {
    let fromFrame: Int?
    let toFrame: Int?
    let lens: String
    let filter: String
    let notes: String
}

struct FilmRollRecord: Codable {
    let id: UUID
    let name: String
    let date: Date
    let filmType: String
    let film: String
    let camera: String
    /// Required by older app versions. v3 writes the roll's unique frame lenses here;
    /// restore reads it only when `frameGroups` is absent (v2 and older).
    let lens: String
    let developer: String
    let notes: String
    var devSteps: [FilmDevStepRecord]?
    var statusRaw: String?
    var loadedAt: Date?
    var exposedAt: Date?
    var developingAt: Date?
    var developedAt: Date?
    var doneAt: Date?
    var frameGroups: [FrameGroupRecord]?   // v3+
}

struct SessionRecord: Codable {
    let id: UUID
    let name: String
    let date: Date
    let enlarger: String
    let lens: String
    let paper: String
    let developer: String
    let comment: String
    let prints: [PrintRecord]
}

struct ChemBatchRecord: Codable {
    let name: String
    let notes: String
    let mixedOn: Date
    let maxUnits: Int
    let usedUnits: Int
    let expiryMonths: Int
    let createdAt: Date
}

struct PrintRecord: Codable {
    let id: UUID
    let name: String
    let exposureSeconds: Int
    let exposureTimesData: String
    let aperture: String
    let notes: String
    let rating: Int
    let createdAt: Date
    let photoData: Data?
    let filmRollId: UUID?
    var paper: String?   // v3+
}

enum BackupError: LocalizedError, Equatable {
    case newerVersion(Int)

    var errorDescription: String? {
        switch self {
        case .newerVersion:
            return String(localized: "This backup was created by a newer version of DarkroomLog.")
        }
    }
}

// MARK: - BackupManager

enum BackupManager {

    static let currentVersion = 3

    static func exportData(
        sessions: [Session],
        equipment: [Equipment],
        filmRolls: [FilmRoll],
        chemBatches: [ChemBatch] = []
    ) throws -> Data {
        let backup = BackupData(
            version: currentVersion,
            exportedAt: Date(),
            equipment: equipment.map {
                EquipmentRecord(name: $0.name, category: $0.category)
            },
            filmRolls: filmRolls.map { roll in
                // Not yet reached by the lens→frames migration: export it like a v2 roll
                // (lens, no frame records) so restore converts the lens instead of losing it.
                let legacyLens = roll.frameGroups.isEmpty && !roll.lens.isEmpty
                return FilmRollRecord(
                    id: roll.id, name: roll.name, date: roll.date,
                    filmType: roll.filmType, film: roll.film,
                    camera: roll.camera,
                    lens: legacyLens ? roll.lens : roll.uniqueLenses.joined(separator: ", "),
                    developer: roll.developer, notes: roll.notes,
                    devSteps: roll.sortedDevSteps.map {
                        FilmDevStepRecord(
                            name: $0.name, seconds: $0.seconds, order: $0.order,
                            agitationEnabled: $0.agitationEnabled,
                            agitationInitialSeconds: $0.agitationInitialSeconds,
                            agitationIntervalSeconds: $0.agitationIntervalSeconds,
                            agitationDurationSeconds: $0.agitationDurationSeconds
                        )
                    },
                    statusRaw: roll.statusRaw,
                    loadedAt: roll.loadedAt,
                    exposedAt: roll.exposedAt,
                    developingAt: roll.developingAt,
                    developedAt: roll.developedAt,
                    doneAt: roll.doneAt,
                    frameGroups: legacyLens ? nil : roll.sortedFrameGroups.map {
                        FrameGroupRecord(
                            fromFrame: $0.fromFrame, toFrame: $0.toFrame,
                            lens: $0.lens, filter: $0.filter, notes: $0.notes
                        )
                    }
                )
            },
            sessions: sessions.map { s in
                SessionRecord(
                    id: s.id, name: s.name, date: s.date,
                    enlarger: s.enlarger, lens: s.lens,
                    paper: s.paper, developer: s.developer, comment: s.comment,
                    prints: s.prints.map { p in
                        PrintRecord(
                            id: p.id, name: p.name,
                            exposureSeconds: p.exposureTimes.first ?? p.exposureSeconds,
                            exposureTimesData: p.exposureTimes.map(String.init).joined(separator: ","),
                            aperture: p.aperture,
                            notes: p.notes, rating: p.rating,
                            createdAt: p.createdAt,
                            photoData: p.photoData,
                            filmRollId: p.filmRoll?.id,
                            paper: p.paper
                        )
                    }
                )
            },
            chemBatches: chemBatches.map {
                ChemBatchRecord(
                    name: $0.name, notes: $0.notes,
                    mixedOn: $0.mixedOn, maxUnits: $0.maxUnits,
                    usedUnits: $0.usedUnits, expiryMonths: $0.expiryMonths,
                    createdAt: $0.createdAt
                )
            }
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(backup)
    }

    /// Decodes any backup up to `currentVersion`; older versions use the same structs
    /// (every field added since is optional).
    static func decode(_ data: Data) throws -> BackupData {
        struct VersionProbe: Decodable { let version: Int }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup: BackupData
        do {
            backup = try decoder.decode(BackupData.self, from: data)
        } catch {
            // A newer format may no longer fit these structs: report its version, not its shape.
            if let probe = try? decoder.decode(VersionProbe.self, from: data), probe.version > currentVersion {
                throw BackupError.newerVersion(probe.version)
            }
            throw error
        }
        guard backup.version <= currentVersion else { throw BackupError.newerVersion(backup.version) }
        return backup
    }

    static func restore(from url: URL, context: ModelContext) throws {
        // Decode fully BEFORE touching the store: a corrupt, incompatible or newer file
        // throws here, leaving existing data untouched.
        let backup = try decode(Data(contentsOf: url))
        try restore(backup, context: context)
    }

    /// Replaces the whole store with `backup` in one transaction. On any error the context
    /// is rolled back, so existing data stays as it was. `beforeSave` is a test seam that
    /// runs right before the final save.
    static func restore(_ backup: BackupData, context: ModelContext,
                        beforeSave: (() throws -> Void)? = nil) throws {
        guard backup.version <= currentVersion else { throw BackupError.newerVersion(backup.version) }
        // Commit edits made before the restore, so a rollback undoes only the restore.
        if context.hasChanges { try context.save() }
        do {
            try replaceAll(with: backup, context: context)
            try beforeSave?()
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    // MARK: - Private

    /// Queues the whole replacement as pending changes; the caller saves or rolls back.
    /// Conversions of older formats happen here, keyed on the missing field (§5.5), never
    /// via the one-time launch migrations — their flags are already set on the device.
    private static func replaceAll(with backup: BackupData, context: ModelContext) throws {
        // Delete existing data as pending changes (not immediate batch deletes) so the
        // whole restore — deletes + inserts — commits atomically in the final save().
        // Every model type is cleared, orphans included, so the store holds exactly the backup.
        try deleteAll(Session.self, context)
        try deleteAll(Print.self, context)
        try deleteAll(FilmRoll.self, context)
        try deleteAll(FilmDevStep.self, context)
        try deleteAll(FrameGroup.self, context)
        try deleteAll(Equipment.self, context)
        try deleteAll(ChemBatch.self, context)

        // Equipment: one record per name within a category (§7.2); the first in backup order wins.
        var seenNames: [String: Set<String>] = [:]
        for rec in backup.equipment {
            let key = EquipmentStore.normalized(rec.name)
            guard seenNames[rec.category, default: []].insert(key).inserted else { continue }
            context.insert(Equipment(name: rec.name, category: rec.category))
        }

        // Film rolls; keep the UUID for print linkage.
        var rollMap: [UUID: FilmRoll] = [:]
        for rec in backup.filmRolls {
            let roll = FilmRoll(
                name: rec.name, filmType: rec.filmType, film: rec.film,
                camera: rec.camera, developer: rec.developer, notes: rec.notes
            )
            roll.id = rec.id
            roll.date = rec.date
            roll.loadedAt = rec.loadedAt
            roll.exposedAt = rec.exposedAt
            roll.developingAt = rec.developingAt
            roll.developedAt = rec.developedAt
            roll.doneAt = rec.doneAt
            if let status = rec.statusRaw {
                roll.statusRaw = status
            } else {
                // Pre-v1.8 backup (§5.4): no status means the roll is done.
                roll.statusRaw = FilmRollStatus.done.rawValue
                roll.doneAt = rec.doneAt ?? rec.date
            }
            context.insert(roll)

            if let groups = rec.frameGroups {
                // v3: frame records are the truth; `lens` is only a summary for old versions.
                for g in groups {
                    let group = FrameGroup(fromFrame: g.fromFrame, toFrame: g.toFrame,
                                           lens: g.lens, filter: g.filter, notes: g.notes)
                    context.insert(group)
                    roll.frameGroups.append(group)
                }
            } else if !rec.lens.isEmpty {
                // v2 and older: the roll-level lens becomes one "all frames" record.
                let group = FrameGroup(lens: rec.lens)
                context.insert(group)
                roll.frameGroups.append(group)
            }

            // Renumber 0…n−1 in backed-up order: older stores could leave duplicate or gapped
            // `order` values; ties keep their position in the file.
            let stepRecs = (rec.devSteps ?? []).enumerated()
                .sorted { ($0.element.order, $0.offset) < ($1.element.order, $1.offset) }
                .map(\.element)
            for (index, stepRec) in stepRecs.enumerated() {
                let step = FilmDevStep(name: stepRec.name, seconds: stepRec.seconds, order: index)
                step.agitationEnabled = stepRec.agitationEnabled ?? false
                step.agitationInitialSeconds = stepRec.agitationInitialSeconds ?? 0
                step.agitationIntervalSeconds = stepRec.agitationIntervalSeconds ?? 30
                step.agitationDurationSeconds = stepRec.agitationDurationSeconds ?? 10
                context.insert(step)
                roll.devSteps.append(step)
            }
            rollMap[rec.id] = roll
        }

        // Restore sessions and prints
        for sRec in backup.sessions {
            let session = Session(
                name: sRec.name, enlarger: sRec.enlarger, lens: sRec.lens,
                paper: sRec.paper, developer: sRec.developer, comment: sRec.comment
            )
            session.id = sRec.id
            session.date = sRec.date
            context.insert(session)

            for pRec in sRec.prints {
                let p = Print(notes: pRec.notes)
                p.id = pRec.id
                p.name = pRec.name
                p.exposureSeconds = pRec.exposureSeconds
                p.exposureTimesData = pRec.exposureTimesData
                p.exposureTimes = pRec.exposureTimesData.split(separator: ",").compactMap { Int($0) }
                p.aperture = pRec.aperture
                // v3 carries the print's own paper (empty is a value); older backups
                // only had the session's paper.
                p.paper = pRec.paper ?? sRec.paper
                p.rating = pRec.rating
                p.createdAt = pRec.createdAt
                p.photoData = pRec.photoData
                p.session = session
                if let rollId = pRec.filmRollId {
                    p.filmRoll = rollMap[rollId]
                }
                context.insert(p)
                session.prints.append(p)
            }
        }

        // Restore chemistry batches (v2+ backups)
        for rec in backup.chemBatches ?? [] {
            let batch = ChemBatch(
                name: rec.name, notes: rec.notes,
                mixedOn: rec.mixedOn, maxUnits: rec.maxUnits,
                expiryMonths: rec.expiryMonths
            )
            batch.usedUnits = rec.usedUnits
            batch.createdAt = rec.createdAt
            context.insert(batch)
        }
    }

    private static func deleteAll<T: PersistentModel>(_ type: T.Type, _ context: ModelContext) throws {
        for item in try context.fetch(FetchDescriptor<T>()) { context.delete(item) }
    }
}
