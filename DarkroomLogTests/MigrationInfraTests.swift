import Foundation
import SwiftData
import Testing
@testable import DarkroomLog

@MainActor
struct MigrationInfraTests {
    private struct Boom: Error {}

    @Test func flagSetAfterSuccess() {
        let defaults = makeTestDefaults()
        runOnce("k", defaults: defaults) {}
        #expect(defaults.bool(forKey: "k"))
    }

    @Test func flagNotSetWhenBodyThrows() {
        let defaults = makeTestDefaults()
        runOnce("k", defaults: defaults) { throw Boom() }
        #expect(!defaults.bool(forKey: "k"))
    }

    @Test func secondRunSkipsBody() {
        let defaults = makeTestDefaults()
        var calls = 0
        runOnce("k", defaults: defaults) { calls += 1 }
        runOnce("k", defaults: defaults) { calls += 1 }
        #expect(calls == 1)
    }

    @Test func legacyRollBecomesDone() throws {
        let context = try makeTestContext()
        let defaults = makeTestDefaults()
        let roll = FilmRoll(name: "Old")
        roll.loadedAt = nil
        roll.statusRaw = FilmRollStatus.loaded.rawValue
        context.insert(roll)
        try context.save()

        migrateLegacyRollsToDone(context: context, defaults: defaults)

        #expect(roll.rollStatus == .done)
        #expect(roll.doneAt == roll.date)
        #expect(defaults.bool(forKey: "didMigrateRollStatusV18"))
    }

    @Test func printExposuresParsedFromCSV() throws {
        let context = try makeTestContext()
        let defaults = makeTestDefaults()
        let p = Print()
        p.exposureTimesData = "10,20"
        context.insert(p)
        try context.save()

        migratePrintExposures(context: context, defaults: defaults)

        #expect(p.exposureTimes == [10, 20])
        #expect(defaults.bool(forKey: "didMigratePrintExposuresToArray"))
    }
}
