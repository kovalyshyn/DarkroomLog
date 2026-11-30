import Foundation
import SwiftData
import Testing
@testable import DarkroomLog

@MainActor
struct DevStepsTests {
    private func makeRoll(_ names: [String], in context: ModelContext) -> FilmRoll {
        let roll = FilmRoll(name: "R")
        context.insert(roll)
        for n in names {
            roll.appendDevStep(FilmDevStep(name: n, seconds: 60), context: context)
        }
        return roll
    }

    private func names(_ roll: FilmRoll) -> [String] { roll.sortedDevSteps.map(\.name) }
    private func orders(_ roll: FilmRoll) -> [Int] { roll.sortedDevSteps.map(\.order) }

    @Test func removeThenAppendKeepsUniqueOrder() throws {
        let context = try makeTestContext()
        let roll = makeRoll(["a", "b", "c"], in: context)
        roll.removeDevStep(roll.sortedDevSteps[0], context: context)
        roll.appendDevStep(FilmDevStep(name: "d"), context: context)
        #expect(orders(roll) == [0, 1, 2])
        #expect(names(roll) == ["b", "c", "d"])
    }

    @Test func insertAfterRenumbers() throws {
        let context = try makeTestContext()
        let roll = makeRoll(["a", "b", "c"], in: context)
        roll.insertDevStep(FilmDevStep(name: "x"), after: roll.sortedDevSteps[0], context: context)
        #expect(names(roll) == ["a", "x", "b", "c"])
        #expect(orders(roll) == [0, 1, 2, 3])
    }

    @Test func moveRenumbers() throws {
        let context = try makeTestContext()
        let roll = makeRoll(["a", "b", "c"], in: context)
        roll.moveDevSteps(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(names(roll) == ["b", "c", "a"])
        #expect(orders(roll) == [0, 1, 2])
    }

    @Test func copyReplace() throws {
        let context = try makeTestContext()
        let target = makeRoll(["old1", "old2"], in: context)
        let source = makeRoll(["dev", "fix"], in: context)
        let agit = source.sortedDevSteps[0]
        agit.seconds = 420
        agit.agitationEnabled = true
        agit.agitationInitialSeconds = 15
        agit.agitationIntervalSeconds = 45
        agit.agitationDurationSeconds = 7

        target.copyDevSteps(from: source, replace: true, context: context)

        #expect(names(target) == ["dev", "fix"])
        #expect(orders(target) == [0, 1])
        let copy = target.sortedDevSteps[0]
        #expect(copy.seconds == 420)
        #expect(copy.agitationEnabled)
        #expect(copy.agitationInitialSeconds == 15)
        #expect(copy.agitationIntervalSeconds == 45)
        #expect(copy.agitationDurationSeconds == 7)
        #expect(copy !== agit)
        #expect(names(source) == ["dev", "fix"])
        #expect(source.devSteps.count == 2)
        let all = try context.fetch(FetchDescriptor<FilmDevStep>())
        #expect(all.count == 4)
    }

    @Test func copyAppend() throws {
        let context = try makeTestContext()
        let target = makeRoll(["old1", "old2"], in: context)
        let source = makeRoll(["dev", "fix"], in: context)
        target.copyDevSteps(from: source, replace: false, context: context)
        #expect(names(target) == ["old1", "old2", "dev", "fix"])
        #expect(orders(target) == [0, 1, 2, 3])
        #expect(names(source) == ["dev", "fix"])
    }
}
