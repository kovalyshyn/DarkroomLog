import Foundation
import SwiftData
import Testing
@testable import DarkroomLog

@MainActor
struct DuplicationTests {
    @Test func sessionDuplicate() throws {
        let context = try makeTestContext()
        let s = Session(name: "X", enlarger: "E", lens: "L", paper: "P", developer: "D", comment: "C")
        s.date = Date(timeIntervalSince1970: 0)
        context.insert(s)
        let p = Print(exposureTimes: [5])
        context.insert(p)
        s.prints.append(p)

        let c = s.duplicated()
        #expect(c.name == "X copy")
        #expect(c.enlarger == "E" && c.lens == "L" && c.paper == "P" && c.developer == "D")
        #expect(c.comment == "C")
        #expect(c.prints.isEmpty)
        #expect(c.id != s.id)
        #expect(c.date > s.date)
        #expect(s.prints.count == 1)
    }

    @Test func printDuplicate() throws {
        let context = try makeTestContext()
        let roll = FilmRoll(name: "R")
        context.insert(roll)
        let s = Session(name: "S")
        context.insert(s)
        let p = Print(exposureTimes: [5, 12], notes: "n")
        p.name = "N"; p.aperture = "f/8"; p.rating = 3; p.paper = "Ilford"
        p.photoData = Data([1, 2]); p.filmRoll = roll; p.session = s

        let c = p.duplicated()
        #expect(c.exposureTimes == [5, 12])
        #expect(c.name == "N" && c.aperture == "f/8" && c.rating == 3)
        #expect(c.paper == "Ilford" && c.notes == "n")
        #expect(c.filmRoll === roll)
        #expect(c.photoData == nil)
        #expect(c.session == nil)
        #expect(c.id != p.id)
    }

    @Test func rollDuplicate() throws {
        let context = try makeTestContext()
        let r = FilmRoll(name: "Name", filmType: "120", film: "HP5", camera: "Mamiya", lens: "80", developer: "D76", notes: "note")
        context.insert(r)
        r.appendDevStep(FilmDevStep(name: "Dev", seconds: 300), context: context)
        r.appendDevStep(FilmDevStep(name: "Fix", seconds: 120), context: context)
        let g = FrameGroup(fromFrame: 1, toFrame: 3, lens: "50")
        context.insert(g)
        r.frameGroups.append(g)
        r.setStatus(.developed)

        let c = r.duplicated()
        #expect(c.name.isEmpty && c.notes.isEmpty)
        #expect(c.filmType == "120" && c.film == "HP5" && c.camera == "Mamiya" && c.developer == "D76")
        #expect(c.frameGroups.isEmpty)
        #expect(c.rollStatus == .loaded)
        #expect(c.sortedDevSteps.map(\.name) == ["Dev", "Fix"])
        #expect(c.sortedDevSteps.map(\.order) == [0, 1])
        #expect(c.sortedDevSteps[0] !== r.sortedDevSteps[0])
        #expect(c.id != r.id)
        #expect(r.devSteps.count == 2)
    }

    @Test func chemBatchDuplicate() throws {
        let old = Calendar.current.date(byAdding: .month, value: -3, to: Date())!
        let b = ChemBatch(name: "D76", notes: "n", mixedOn: old, maxUnits: 12, expiryMonths: 4)
        b.usedUnits = 7
        let c = b.duplicated()
        #expect(c.name == "D76" && c.notes == "n" && c.maxUnits == 12 && c.expiryMonths == 4)
        #expect(c.usedUnits == 0)
        #expect(Calendar.current.isDateInToday(c.mixedOn))
    }

    @Test func frameGroupDuplicate() {
        let g = FrameGroup(fromFrame: 2, toFrame: 5, lens: "50", filter: "Y", notes: "n")
        let c = g.duplicated()
        #expect(c.fromFrame == 2 && c.toFrame == 5 && c.lens == "50" && c.filter == "Y" && c.notes == "n")
        #expect(c !== g)
    }

    @Test func deleteRollNullsPrintLinks() throws {
        let context = try makeTestContext()
        let roll = FilmRoll(name: "R")
        let other = FilmRoll(name: "O")
        context.insert(roll); context.insert(other)
        let p1 = Print(); p1.filmRoll = roll
        let p2 = Print(); p2.filmRoll = other
        context.insert(p1); context.insert(p2)

        deleteRoll(roll, context: context)
        try context.save()

        #expect(p1.filmRoll == nil)
        #expect(p2.filmRoll === other)
        let rolls = try context.fetch(FetchDescriptor<FilmRoll>())
        #expect(rolls.count == 1)
    }

    @Test func copySummaries() {
        let s = Session(name: "Sess", enlarger: "E", lens: "", paper: "P", developer: "")
        let d = s.date.formatted(date: .abbreviated, time: .omitted)
        #expect(s.copySummary == "Sess · \(d) · E · P")

        let r = FilmRoll(name: "", filmType: "135", film: "HP5", camera: "", developer: "D76")
        #expect(r.copySummary == "HP5 (135) · HP5 · D76")

        let p = Print(exposureTimes: [5, 75])
        p.aperture = "f/8"
        #expect(p.copySummary == "5s · 1:15 · f/8")
        p.name = "Dock"; p.paper = "Ilford"
        #expect(p.copySummary == "Dock · 5s · 1:15 · f/8 · Ilford")

        let b = ChemBatch(name: "D76", maxUnits: 20)
        b.usedUnits = 3
        #expect(b.copySummary == "D76 · 3/20 rolls")
    }
}
