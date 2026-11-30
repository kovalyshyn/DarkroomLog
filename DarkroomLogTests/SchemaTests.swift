import Foundation
import SwiftData
import Testing
@testable import DarkroomLog

@MainActor
struct SchemaTests {
    @Test func allCasesOrder() {
        #expect(EquipmentType.allCases == [.enlarger, .camera, .lens, .filter, .paper, .filmStock, .developer])
        #expect(EquipmentType.filter.label == "Filter")
        #expect(EquipmentType.filter.pluralLabel == "Filters")
    }

    @Test func frameGroupsCascade() throws {
        let context = try makeTestContext()
        let roll = FilmRoll(name: "R")
        context.insert(roll)
        roll.frameGroups.append(FrameGroup(fromFrame: 1, toFrame: 12, lens: "50mm", filter: "Yellow"))
        try context.save()
        #expect(try context.fetch(FetchDescriptor<FrameGroup>()).count == 1)

        context.delete(roll)
        try context.save()
        #expect(try context.fetch(FetchDescriptor<FrameGroup>()).isEmpty)
    }

    @Test func printPaperDefaultsEmpty() {
        #expect(Print().paper == "")
    }
}
