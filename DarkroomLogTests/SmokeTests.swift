import Foundation
import SwiftData
import Testing
@testable import DarkroomLog

@MainActor
struct SmokeTests {
    @Test func containerOpens() throws {
        let context = try makeTestContext()
        context.insert(Session(name: "x"))
        try context.save()

        let sessions = try context.fetch(FetchDescriptor<Session>())
        #expect(sessions.map(\.name) == ["x"])
    }
}
