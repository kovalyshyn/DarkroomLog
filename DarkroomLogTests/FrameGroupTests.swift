import Testing
import Foundation
import SwiftData
@testable import DarkroomLog

@MainActor
struct FrameGroupTests {
    private func group(_ from: Int?, _ to: Int?, _ lens: String, _ filter: String) -> FrameGroup {
        FrameGroup(fromFrame: from, toFrame: to, lens: lens, filter: filter)
    }

    @Test func rowTitle() {
        #expect(group(1, 2, "50mm", "Yellow").rowTitle == "1–2 · 50mm · Yellow")
        #expect(group(3, 5, "50mm", "").rowTitle == "3–5 · 50mm · no filter")
        #expect(group(7, 7, "50mm", "").rowTitle == "7 · 50mm · no filter")
        #expect(group(nil, nil, "50mm", "").rowTitle == "All frames · 50mm · no filter")
        #expect(group(1, 2, "", "Red").rowTitle == "1–2 · Red")
    }

    @Test func sortOrder() {
        let roll = FilmRoll()
        roll.frameGroups = [group(6, 12, "35mm", ""), group(nil, nil, "50mm", ""), group(1, 2, "50mm", "")]
        #expect(roll.sortedFrameGroups.map(\.rangeLabel) == ["All frames", "1–2", "6–12"])
    }

    @Test func uniqueLensesDedupes() {
        let roll = FilmRoll()
        roll.frameGroups = [group(1, 2, "50mm", "Red"), group(3, 4, "", ""),
                            group(5, 6, "50mm", "Red"), group(7, 8, "35mm", "")]
        #expect(roll.uniqueLenses == ["50mm", "35mm"])
        #expect(roll.uniqueFilters == ["Red"])
    }

    @Test func defaultsContinueFromLast() {
        let roll = FilmRoll()
        let empty = roll.newFrameGroupDefaults()
        #expect(empty.from == 1 && empty.to == 1 && empty.lens == "" && empty.filter == "")
        roll.frameGroups = [group(1, 2, "50mm", ""), group(3, 5, "35mm", "Orange")]
        let d = roll.newFrameGroupDefaults()
        #expect(d.from == 6 && d.to == 6 && d.lens == "35mm" && d.filter == "Orange")

        // Only an "All frames" record (every migrated roll): keep its lens and filter, start at 1.
        let migrated = FilmRoll()
        migrated.frameGroups = [group(nil, nil, "50mm", "Yellow")]
        let m = migrated.newFrameGroupDefaults()
        #expect(m.from == 1 && m.to == 1 && m.lens == "50mm" && m.filter == "Yellow")

        // A ranged record still wins over an "All frames" one.
        migrated.frameGroups.append(group(1, 4, "35mm", ""))
        let r = migrated.newFrameGroupDefaults()
        #expect(r.from == 5 && r.to == 5 && r.lens == "35mm" && r.filter == "")
    }

    @Test func migrationCreatesAllFramesGroup() throws {
        let context = try makeTestContext()
        let defaults = makeTestDefaults()
        let roll = FilmRoll()
        roll.lens = "50mm"
        context.insert(roll)
        try context.save()

        migrateRollLensToFrames(context: context, defaults: defaults)

        #expect(roll.frameGroups.count == 1)
        #expect(roll.frameGroups[0].isAllFrames)
        #expect(roll.frameGroups[0].lens == "50mm")
        #expect(roll.lens == "")
        #expect(defaults.bool(forKey: "didMoveRollLensToFramesV111"))
    }

    @Test func migrationSkipsRollWithGroups() throws {
        let context = try makeTestContext()
        let roll = FilmRoll()
        roll.lens = "50mm"
        let g = group(1, 2, "35mm", "")
        roll.frameGroups.append(g)
        context.insert(roll)
        try context.save()

        migrateRollLensToFrames(context: context, defaults: makeTestDefaults())

        #expect(roll.frameGroups.count == 1)
        #expect(roll.lens == "50mm")
    }

    @Test func migrationSkipsEmptyLens() throws {
        let context = try makeTestContext()
        let roll = FilmRoll()
        context.insert(roll)
        try context.save()

        migrateRollLensToFrames(context: context, defaults: makeTestDefaults())

        #expect(roll.frameGroups.isEmpty)
    }

    @Test func migrationRunsOnce() throws {
        let context = try makeTestContext()
        let defaults = makeTestDefaults()
        let roll = FilmRoll()
        roll.lens = "50mm"
        context.insert(roll)
        try context.save()

        migrateRollLensToFrames(context: context, defaults: defaults)
        roll.lens = "85mm"
        migrateRollLensToFrames(context: context, defaults: defaults)

        #expect(roll.frameGroups.count == 1)
        #expect(roll.lens == "85mm")
    }
}
