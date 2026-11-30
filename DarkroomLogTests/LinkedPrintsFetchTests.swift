import Testing
import Foundation
import SwiftData
@testable import DarkroomLog

@MainActor
struct LinkedPrintsFetchTests {
    @Test func linkedPrintsFetch() throws {
        let context = try makeTestContext()
        let rollA = FilmRoll(name: "A")
        let rollB = FilmRoll(name: "B")
        context.insert(rollA)
        context.insert(rollB)
        let p1 = Print(); p1.filmRoll = rollA; p1.createdAt = Date(timeIntervalSince1970: 200)
        let p2 = Print(); p2.filmRoll = rollA; p2.createdAt = Date(timeIntervalSince1970: 100)
        let p3 = Print(); p3.filmRoll = rollB
        context.insert(p1); context.insert(p2); context.insert(p3)
        try context.save()

        let rollID = rollA.id
        let descriptor = FetchDescriptor<Print>(
            predicate: #Predicate { $0.filmRoll?.id == rollID },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        let result = try context.fetch(descriptor)
        #expect(result.count == 2)
        #expect(result.map(\.createdAt) == [p2.createdAt, p1.createdAt])
    }
}
