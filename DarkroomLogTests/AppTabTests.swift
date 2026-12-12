import Testing
@testable import DarkroomLog

@MainActor
struct AppTabTests {
    @Test func resolvesKnownValue() {
        #expect(AppTab.resolve("lightTable") == .lightTable)
        #expect(AppTab.resolve("chemistry") == .chemistry)
    }

    @Test func resolvesMeter() {
        #expect(AppTab.resolve("meter") == .meter)
    }

    @Test func unknownFallsBackToDarkroom() {
        #expect(AppTab.resolve("junk") == .darkroom)
        #expect(AppTab.resolve("") == .darkroom)
    }
}
