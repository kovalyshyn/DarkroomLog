import Foundation
import SwiftData

enum EquipmentError: Error, Equatable { case emptyName, duplicate }

/// Equipment directory logic: unique names per category, rename that propagates
/// to every record storing the old name, duplicate naming, dedupe.
@MainActor
struct EquipmentStore {
    let context: ModelContext

    static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }

    func items(_ type: EquipmentType) -> [Equipment] {
        let raw = type.rawValue
        let descriptor = FetchDescriptor<Equipment>(
            predicate: #Predicate { $0.category == raw },
            sortBy: [SortDescriptor(\.name)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    @discardableResult
    func add(_ name: String, type: EquipmentType) throws -> Equipment {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { throw EquipmentError.emptyName }
        guard !exists(trimmed, in: type, excluding: nil) else { throw EquipmentError.duplicate }
        let item = Equipment(name: trimmed, equipmentType: type)
        context.insert(item)
        try context.save()
        return item
    }

    func rename(_ item: Equipment, to newName: String) throws {
        let trimmed = newName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { throw EquipmentError.emptyName }
        guard let type = EquipmentType(rawValue: item.category) else { return }
        guard !exists(trimmed, in: type, excluding: item) else { throw EquipmentError.duplicate }

        let old = item.name
        item.name = trimmed
        if old != trimmed {
            try propagate(from: old, to: trimmed, type: type)
        }
        try context.save()
    }

    @discardableResult
    func duplicate(_ item: Equipment) throws -> Equipment {
        guard let type = EquipmentType(rawValue: item.category) else { throw EquipmentError.duplicate }
        let base = item.name.trimmingCharacters(in: .whitespaces)
        var candidate = String(localized: "\(base) copy")
        var n = 2
        while exists(candidate, in: type, excluding: nil) {
            candidate = String(localized: "\(base) copy \(n)")
            n += 1
        }
        return try add(candidate, type: type)
    }

    /// Keeps the first item (name-sorted) of each duplicate group per category.
    func dedupe() {
        for type in EquipmentType.allCases {
            var seen = Set<String>()
            for item in items(type) {
                if !seen.insert(Self.normalized(item.name)).inserted {
                    context.delete(item)
                }
            }
        }
    }

    // MARK: - Private

    private func exists(_ name: String, in type: EquipmentType, excluding: Equipment?) -> Bool {
        let key = Self.normalized(name)
        return items(type).contains { $0 !== excluding && Self.normalized($0.name) == key }
    }

    /// §7.3: fields exactly equal to the old name get the new one.
    private func propagate(from old: String, to new: String, type: EquipmentType) throws {
        func swap(_ field: inout String) { if field == old { field = new } }

        switch type {
        case .enlarger:
            for s in try context.fetch(FetchDescriptor<Session>()) { swap(&s.enlarger) }
        case .lens:
            for s in try context.fetch(FetchDescriptor<Session>()) { swap(&s.lens) }
            for g in try context.fetch(FetchDescriptor<FrameGroup>()) { swap(&g.lens) }
            for r in try context.fetch(FetchDescriptor<FilmRoll>()) { swap(&r.lens) }
        case .paper:
            for s in try context.fetch(FetchDescriptor<Session>()) { swap(&s.paper) }
            for p in try context.fetch(FetchDescriptor<Print>()) { swap(&p.paper) }
        case .developer:
            for s in try context.fetch(FetchDescriptor<Session>()) { swap(&s.developer) }
            for r in try context.fetch(FetchDescriptor<FilmRoll>()) { swap(&r.developer) }
        case .camera:
            for r in try context.fetch(FetchDescriptor<FilmRoll>()) { swap(&r.camera) }
        case .filmStock:
            for r in try context.fetch(FetchDescriptor<FilmRoll>()) { swap(&r.film) }
        case .filter:
            for g in try context.fetch(FetchDescriptor<FrameGroup>()) { swap(&g.filter) }
        }
    }
}
