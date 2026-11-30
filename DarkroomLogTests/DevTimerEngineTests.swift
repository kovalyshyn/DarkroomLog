import Testing
import Foundation
@testable import DarkroomLog

@MainActor
struct DevTimerEngineTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)

    func at(_ s: Double) -> Date { t0.addingTimeInterval(s) }

    func makeEngine(agitation: AgitationScheme? = nil) -> DevTimerEngine {
        DevTimerEngine(steps: [
            .init(name: "Developer", seconds: 60, agitation: agitation),
            .init(name: "Fixer", seconds: 30, agitation: nil)
        ])
    }

    @Test func stepEndsAtTarget() {
        var e = makeEngine()
        e.tap(at: t0)
        #expect(e.tick(at: at(59)) == [])
        #expect(e.tick(at: at(60)) == [.stepEnded(0)])
        #expect(e.phase == .awaitingNextStep)
        #expect(e.stepIndex == 1)
    }

    @Test func pauseExcluded() {
        var e = makeEngine()
        e.tap(at: t0)
        e.tap(at: at(10))
        e.tap(at: at(100))
        #expect(e.elapsed(at: at(105)) == 15)
    }

    @Test func lastStepFinishes() {
        var e = makeEngine()
        e.tap(at: t0)
        _ = e.tick(at: at(60))
        e.tap(at: at(70))
        #expect(e.tick(at: at(100)) == [.stepEnded(1), .finished])
        #expect(e.phase == .finished)
    }

    @Test func backgroundCatchUpEndsOnlyCurrentStep() {
        var e = makeEngine()
        e.tap(at: t0)
        #expect(e.tick(at: at(500)) == [.stepEnded(0)])
        #expect(e.stepIndex == 1)
        #expect(e.phase == .awaitingNextStep)
    }

    @Test func addMinuteWhileRunning() {
        var e = makeEngine()
        e.tap(at: t0)
        e.addMinute(at: at(50))
        #expect(e.tick(at: at(60)) == [.minuteBell])
        #expect(e.tick(at: at(120)) == [.stepEnded(0)])
    }

    @Test func addMinuteTwice() {
        var e = makeEngine()
        e.tap(at: t0)
        e.addMinute(at: at(5))
        e.addMinute(at: at(6))
        #expect(e.target(of: 0) == 180)
    }

    @Test func addMinuteAfterStepEnd() {
        var e = makeEngine()
        e.tap(at: t0)
        #expect(e.tick(at: at(60)) == [.stepEnded(0)])
        e.addMinute(at: at(90))
        #expect(e.stepIndex == 0)
        #expect(e.phase == .running)
        #expect(e.elapsed(at: at(90)) == 60)
        #expect(e.tick(at: at(150)) == [.stepEnded(0)])
    }

    @Test func addMinuteAfterFinish() {
        var e = makeEngine()
        e.tap(at: t0)
        _ = e.tick(at: at(60))
        e.tap(at: at(70))
        #expect(e.tick(at: at(100)) == [.stepEnded(1), .finished])
        e.addMinute(at: at(120))
        #expect(e.stepIndex == 1)
        #expect(e.phase == .running)
        #expect(e.target(of: 1) == 90)
        #expect(e.elapsed(at: at(120)) == 30)
    }

    @Test func addMinuteWhenIdleNoop() {
        var e = makeEngine()
        e.addMinute(at: t0)
        #expect(e.phase == .idle)
        #expect(e.target(of: 0) == 60)
    }

    @Test func skipAdvances() {
        var e = makeEngine()
        e.tap(at: t0)
        e.skip(at: at(5))
        #expect(e.phase == .awaitingNextStep)
        #expect(e.stepIndex == 1)
    }

    @Test func agitationWindow() {
        var e = makeEngine(agitation: AgitationScheme(initialSeconds: 30, intervalSeconds: 60, durationSeconds: 10))
        e.tap(at: t0)
        #expect(e.isAgitating(at: at(0)))
        #expect(e.isAgitating(at: at(30)))
        #expect(!e.isAgitating(at: at(45)))
        #expect(e.isAgitating(at: at(60)))
        #expect(e.isAgitating(at: at(69)))
        #expect(!e.isAgitating(at: at(70)))
    }

    @Test func noMinuteBellWithAgitation() {
        var e = DevTimerEngine(steps: [
            .init(name: "Developer", seconds: 180,
                  agitation: AgitationScheme(initialSeconds: 30, intervalSeconds: 60, durationSeconds: 10))
        ])
        e.tap(at: t0)
        #expect(e.tick(at: at(60)) == [])
        #expect(e.tick(at: at(120)) == [])
    }
}
