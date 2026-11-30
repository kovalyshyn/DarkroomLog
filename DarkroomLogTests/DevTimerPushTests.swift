import Testing
import Foundation
import SwiftUI
import SwiftData
import UIKit
@testable import DarkroomLog

/// Main run-loop heartbeat, read by the watchdog thread.
nonisolated(unsafe) private var heartbeat = 0
nonisolated(unsafe) private var watchdogArmed = false

/// An endless SwiftUI update loop never gives control back to the test, so it cannot fail an
/// `#expect`; instead this thread crashes the test run when the main run loop stops turning.
nonisolated private func startWatchdog(stallLimit: Double = 20) {
    watchdogArmed = true
    Thread.detachNewThread {
        var last = heartbeat
        var stalled = 0.0
        while watchdogArmed {
            usleep(250_000)
            if heartbeat != last {
                last = heartbeat
                stalled = 0
            } else {
                stalled += 0.25
            }
            if stalled >= stallLimit && watchdogArmed {
                fatalError("Main thread stuck for \(Int(stallLimit)) s after tapping Start Dev Timer (SwiftUI update loop)")
            }
        }
    }
}

private func allViews(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(allViews) }

/// The list shown on screen, other than `except`.
@MainActor
private func visibleList(in window: UIWindow, except: UICollectionView? = nil) -> UICollectionView? {
    allViews(window).compactMap { $0 as? UICollectionView }.first { $0.window != nil && $0 !== except }
}

/// Waits up to 10 s for the stack to show `count` screens with no transition running.
@MainActor
private func waitForStack(_ nav: UINavigationController, count: Int) async throws -> Bool {
    for _ in 0..<40 {
        if nav.viewControllers.count == count && nav.transitionCoordinator == nil { return true }
        try await Task.sleep(for: .milliseconds(250))
    }
    return false
}

@MainActor
struct DevTimerPushTests {
    /// 1.11 (0a688c0): Light Table → roll → "Start Dev Timer" hung the app — FilmRollDetailView
    /// and the pushed DevTimerView kept re-running each other's body on the main thread. The loop
    /// needs the roll screen to be pushed from the roll list, so the test takes that real path.
    @Test func startDevTimerPushCompletes() async throws {
        let context = try makeTestContext()
        let roll = FilmRoll(name: "Roll", film: "Film 400")
        context.insert(roll)
        let developer = FilmDevStep(name: "Developer", seconds: 20)
        developer.agitationEnabled = true
        roll.appendDevStep(developer, context: context)
        roll.appendDevStep(FilmDevStep(name: "Fixer", seconds: 20), context: context)
        try context.save()

        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView:
            TabView {
                Tab("Light Table", systemImage: "film") { FilmRollListView() }
            }
            .modelContainer(context.container)
        )
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        let beat = Timer(timeInterval: 0.05, repeats: true) { _ in heartbeat += 1 }
        RunLoop.main.add(beat, forMode: .common)
        startWatchdog()
        defer {
            watchdogArmed = false
            beat.invalidate()
        }

        try await Task.sleep(for: .seconds(1.5))
        let nav = try #require(allViews(window).lazy.compactMap { $0.next as? UINavigationController }.first)
        #expect(nav.viewControllers.count == 1)

        // Light Table: the only row is the roll.
        let list = try #require(visibleList(in: window))
        list.delegate?.collectionView?(list, didSelectItemAt: IndexPath(item: 0, section: 0))
        #expect(try await waitForStack(nav, count: 2))

        // Roll screen: the "Start Dev Timer" section (one row) follows "Development Steps",
        // which holds the steps, "Add Step" and "Copy steps from another roll…".
        let form = try #require(visibleList(in: window, except: list))
        let rows = (0..<form.numberOfSections).map { form.numberOfItems(inSection: $0) }
        let stepsSection = try #require(rows.firstIndex(of: roll.devSteps.count + 2), "rows per section: \(rows)")
        try #require(rows.indices.contains(stepsSection + 1) && rows[stepsSection + 1] == 1, "rows per section: \(rows)")
        let row = IndexPath(item: 0, section: stepsSection + 1)
        form.delegate?.collectionView?(form, didSelectItemAt: row)
        #expect(try await waitForStack(nav, count: 3))
    }
}
