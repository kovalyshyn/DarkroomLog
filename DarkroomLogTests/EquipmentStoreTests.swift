import Foundation
import SwiftData
import Testing
@testable import DarkroomLog

@MainActor
struct EquipmentStoreTests {
    private func makeStore() throws -> (EquipmentStore, ModelContext) {
        let context = try makeTestContext()
        return (EquipmentStore(context: context), context)
    }

    @Test func addRejectsDuplicateIgnoringCaseAndSpaces() throws {
        let (store, _) = try makeStore()
        try store.add("D76", type: .developer)
        #expect(throws: EquipmentError.duplicate) { try store.add(" d76 ", type: .developer) }
        try store.add("D76", type: .paper)
        #expect(store.items(.developer).count == 1)
        #expect(store.items(.paper).count == 1)
    }

    @Test func addRejectsEmpty() throws {
        let (store, _) = try makeStore()
        #expect(throws: EquipmentError.emptyName) { try store.add("   ", type: .lens) }
    }

    @Test func addStoresTrimmedName() throws {
        let (store, _) = try makeStore()
        let item = try store.add("  Rodinal ", type: .developer)
        #expect(item.name == "Rodinal")
    }

    @Test func renamePropagates() throws {
        let (store, context) = try makeStore()
        let enlarger = try store.add("Durst", type: .enlarger)
        let lens = try store.add("EL-Nikkor", type: .lens)
        let paper = try store.add("MGIV", type: .paper)
        let dev = try store.add("D76", type: .developer)
        let camera = try store.add("FM2", type: .camera)
        let film = try store.add("HP5", type: .filmStock)
        let filter = try store.add("Grade 2", type: .filter)

        let print = Print()
        print.paper = "MGIV"
        let session = Session(enlarger: "Durst", lens: "EL-Nikkor", paper: "MGIV", developer: "D76")
        session.prints.append(print)
        let group = FrameGroup(lens: "EL-Nikkor", filter: "Grade 2")
        let roll = FilmRoll(film: "HP5", camera: "FM2", lens: "EL-Nikkor", developer: "D76")
        roll.frameGroups.append(group)
        // Records using other names must stay untouched.
        let other = Session(enlarger: "Other", lens: "Other", paper: "Other", developer: "Other")
        context.insert(session)
        context.insert(roll)
        context.insert(other)

        try store.rename(enlarger, to: "Durst 605")
        #expect(session.enlarger == "Durst 605")
        #expect(other.enlarger == "Other")

        try store.rename(lens, to: "Rodagon")
        #expect(session.lens == "Rodagon")
        #expect(group.lens == "Rodagon")
        #expect(roll.lens == "Rodagon")
        #expect(other.lens == "Other")

        try store.rename(paper, to: "MGIV RC")
        #expect(session.paper == "MGIV RC")
        #expect(print.paper == "MGIV RC")
        #expect(other.paper == "Other")

        try store.rename(dev, to: "D-76")
        #expect(session.developer == "D-76")
        #expect(roll.developer == "D-76")
        #expect(other.developer == "Other")

        try store.rename(camera, to: "FM2n")
        #expect(roll.camera == "FM2n")

        try store.rename(film, to: "HP5+")
        #expect(roll.film == "HP5+")

        try store.rename(filter, to: "Grade 3")
        #expect(group.filter == "Grade 3")
        #expect(group.lens == "Rodagon")
    }

    @Test func renameCaseOnlyOfSameItemSucceeds() throws {
        let (store, context) = try makeStore()
        let dev = try store.add("d76", type: .developer)
        let session = Session(developer: "d76")
        context.insert(session)
        try store.rename(dev, to: "D76")
        #expect(dev.name == "D76")
        #expect(session.developer == "D76")
    }

    @Test func renameToExistingRejected() throws {
        let (store, context) = try makeStore()
        let a = try store.add("D76", type: .developer)
        try store.add("Rodinal", type: .developer)
        let session = Session(developer: "D76")
        context.insert(session)
        #expect(throws: EquipmentError.duplicate) { try store.rename(a, to: " rodinal") }
        #expect(a.name == "D76")
        #expect(session.developer == "D76")
    }

    @Test func renameToEmptyRejected() throws {
        let (store, _) = try makeStore()
        let a = try store.add("D76", type: .developer)
        #expect(throws: EquipmentError.emptyName) { try store.rename(a, to: "  ") }
        #expect(a.name == "D76")
    }

    @Test func duplicateNaming() throws {
        let (store, _) = try makeStore()
        let a = try store.add("MGIV", type: .paper)
        let b = try store.duplicate(a)
        #expect(b.name == "MGIV copy")
        let c = try store.duplicate(a)
        #expect(c.name == "MGIV copy 2")
        #expect(c.category == EquipmentType.paper.rawValue)
    }

    @Test func dedupeKeepsOne() throws {
        let (store, context) = try makeStore()
        context.insert(Equipment(name: "D76", equipmentType: .developer))
        context.insert(Equipment(name: "d76 ", equipmentType: .developer))
        context.insert(Equipment(name: "D76", equipmentType: .developer))
        context.insert(Equipment(name: "D76", equipmentType: .paper))
        let session = Session(developer: "D76")
        context.insert(session)
        store.dedupe()
        #expect(store.items(.developer).count == 1)
        #expect(store.items(.paper).count == 1)
        #expect(session.developer == "D76")
    }

    @Test func deleteKeepsHistory() throws {
        let (store, context) = try makeStore()
        let paper = try store.add("MGIV", type: .paper)
        let session = Session(paper: "MGIV")
        context.insert(session)
        context.delete(paper)
        try context.save()
        #expect(store.items(.paper).isEmpty)
        #expect(session.paper == "MGIV")
    }

    @Test func migrationRunsOnceAndSetsFlag() throws {
        let context = try makeTestContext()
        let defaults = makeTestDefaults()
        context.insert(Equipment(name: "D76", equipmentType: .developer))
        context.insert(Equipment(name: "d76", equipmentType: .developer))
        migrateDedupeEquipment(context: context, defaults: defaults)
        #expect(EquipmentStore(context: context).items(.developer).count == 1)
        #expect(defaults.bool(forKey: "didDedupeEquipmentV111"))
    }
}
