import Testing
import Foundation
import SwiftData
@testable import DarkroomLog

@MainActor
struct PrintPaperTests {
    private func addPrint(_ session: Session, paper: String, at date: Date, in context: ModelContext) -> Print {
        let p = Print()
        p.paper = paper
        p.createdAt = date
        p.session = session
        context.insert(p)
        return p
    }

    @Test func migrationCopiesPaper() throws {
        let context = try makeTestContext()
        let defaults = makeTestDefaults()
        let s = Session(paper: "MGIV")
        context.insert(s)
        let empty = addPrint(s, paper: "", at: Date(), in: context)
        let filled = addPrint(s, paper: "Ilford RC", at: Date(), in: context)
        let noPaper = Session()
        context.insert(noPaper)
        let orphan = addPrint(noPaper, paper: "", at: Date(), in: context)
        try context.save()

        migrateSessionPaperToPrints(context: context, defaults: defaults)

        #expect(empty.paper == "MGIV")
        #expect(filled.paper == "Ilford RC")
        #expect(orphan.paper == "")
        #expect(defaults.bool(forKey: "didCopySessionPaperToPrintsV111"))
    }

    @Test func migrationIdempotent() throws {
        let context = try makeTestContext()
        let defaults = makeTestDefaults()
        let s = Session(paper: "MGIV")
        context.insert(s)
        let p = addPrint(s, paper: "", at: Date(), in: context)
        try context.save()

        migrateSessionPaperToPrints(context: context, defaults: defaults)
        s.paper = "Other"
        p.paper = ""
        migrateSessionPaperToPrints(context: context, defaults: defaults)

        #expect(p.paper == "")
    }

    @Test func paperForNewPrintUsesLastPrint() throws {
        let context = try makeTestContext()
        let s = Session(paper: "Default")
        context.insert(s)
        _ = addPrint(s, paper: "Old", at: Date(timeIntervalSince1970: 100), in: context)
        _ = addPrint(s, paper: "Newest", at: Date(timeIntervalSince1970: 300), in: context)
        _ = addPrint(s, paper: "Mid", at: Date(timeIntervalSince1970: 200), in: context)
        #expect(s.paperForNewPrint == "Newest")
    }

    @Test func paperForNewPrintFallsBackToSession() throws {
        let context = try makeTestContext()
        let s = Session(paper: "Default")
        context.insert(s)
        #expect(s.paperForNewPrint == "Default")
        _ = addPrint(s, paper: "", at: Date(), in: context)
        #expect(s.paperForNewPrint == "Default")
    }
}
