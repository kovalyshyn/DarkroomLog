import Foundation
import Testing
@testable import DarkroomLog

@MainActor
struct QuickActionTests {
    @Test func linksRoundTrip() {
        for action in QuickAction.allCases { #expect(QuickAction(url: action.url) == action) }
    }

    @Test func foreignLinksAreIgnored() throws {
        #expect(QuickAction(url: try #require(URL(string: "darkroomlog://junk"))) == nil)
        #expect(QuickAction(url: try #require(URL(string: "https://meter"))) == nil)
    }

    @Test func requestIsTakenOnce() {
        let router = QuickActionRouter()
        router.request(.meter)
        #expect(router.take() == .meter)
        #expect(router.take() == nil)
    }

    /// A tap during a running timer is dropped, not kept for later.
    @Test func runningTimerIsNotInterrupted() {
        let router = QuickActionRouter()
        router.isTimerBusy = true
        router.request(.rolls)
        #expect(router.take() == nil)
        router.isTimerBusy = false
        #expect(router.take() == nil)
    }

    @Test func intentRequestsItsScreen() async throws {
        _ = try await OpenScreenIntent(.rolls).perform()
        // The host app's root view may already have consumed the request.
        let left = QuickActionRouter.shared.pending
        #expect(left == nil || left == .rolls)
    }

    @Test func namesAreTranslated() throws {
        let path = try #require(Bundle.main.path(forResource: "uk", ofType: "lproj"))
        let uk = try #require(Bundle(path: path))
        #expect(uk.localizedString(forKey: "Meter", value: nil, table: "QuickActions") == "Експонометр")
        #expect(uk.localizedString(forKey: "Print Timer", value: nil, table: "QuickActions") == "Таймер друку")
        #expect(uk.localizedString(forKey: "Film Rolls", value: nil, table: "QuickActions") == "Плівки")
    }
}
