import Foundation

/// Pure time logic of the film-development timer. No UI; the current time is always a parameter.
struct DevTimerEngine {
    struct Step {
        var name: String
        var seconds: Int
        var agitation: AgitationScheme?
    }

    enum Phase: Equatable { case idle, running, paused, awaitingNextStep, finished }
    enum Event: Equatable { case stepEnded(Int), finished, minuteBell }

    private let steps: [Step]
    private var addedSeconds: [Int]
    /// Virtual start of the running step: elapsed = now - runStart (pauses already shifted out).
    private var runStart = Date()
    /// Seconds elapsed in the step at the moment of pausing.
    private var frozenElapsed: TimeInterval = 0
    private var lastTickElapsed = 0

    private(set) var phase: Phase = .idle
    private(set) var stepIndex = 0

    init(steps: [Step]) {
        self.steps = steps
        self.addedSeconds = Array(repeating: 0, count: steps.count)
    }

    func elapsed(at now: Date) -> Int {
        switch phase {
        case .running: return max(0, Int(now.timeIntervalSince(runStart)))
        case .paused: return Int(frozenElapsed)
        case .idle, .awaitingNextStep, .finished: return 0
        }
    }

    func target(of index: Int) -> Int {
        steps[index].seconds + addedSeconds[index]
    }

    func stepEndDate() -> Date? {
        guard phase == .running else { return nil }
        return runStart.addingTimeInterval(TimeInterval(target(of: stepIndex)))
    }

    func isAgitating(at now: Date) -> Bool {
        guard phase == .running, let scheme = steps[stepIndex].agitation else { return false }
        let el = elapsed(at: now)
        if scheme.initialSeconds > 0 && el <= scheme.initialSeconds { return true }
        return scheme.intervalSeconds > 0 &&
            el >= scheme.intervalSeconds &&
            (el % scheme.intervalSeconds) < scheme.durationSeconds
    }

    mutating func tap(at now: Date) {
        guard !steps.isEmpty else { return }
        switch phase {
        case .idle, .awaitingNextStep:
            startStep(at: now)
        case .running:
            frozenElapsed = now.timeIntervalSince(runStart)
            phase = .paused
        case .paused:
            runStart = now.addingTimeInterval(-frozenElapsed)
            phase = .running
        case .finished:
            addedSeconds = Array(repeating: 0, count: steps.count)
            stepIndex = 0
            startStep(at: now)
        }
    }

    mutating func skip(at now: Date) {
        guard phase == .running || phase == .paused else { return }
        endStep()
    }

    mutating func addMinute(at now: Date) {
        switch phase {
        case .idle:
            return
        case .running, .paused:
            addedSeconds[stepIndex] += 60
        case .awaitingNextStep, .finished:
            if phase == .awaitingNextStep { stepIndex -= 1 }
            let previousTarget = target(of: stepIndex)
            addedSeconds[stepIndex] += 60
            runStart = now.addingTimeInterval(-TimeInterval(previousTarget))
            lastTickElapsed = previousTarget
            phase = .running
        }
    }

    mutating func tick(at now: Date) -> [Event] {
        guard phase == .running else { return [] }
        let el = elapsed(at: now)
        if el >= target(of: stepIndex) {
            let ended = stepIndex
            endStep()
            return phase == .finished ? [.stepEnded(ended), .finished] : [.stepEnded(ended)]
        }
        defer { lastTickElapsed = el }
        if steps[stepIndex].agitation == nil && el / 60 > lastTickElapsed / 60 {
            return [.minuteBell]
        }
        return []
    }

    private mutating func startStep(at now: Date) {
        runStart = now
        frozenElapsed = 0
        lastTickElapsed = 0
        phase = .running
    }

    private mutating func endStep() {
        if stepIndex + 1 < steps.count {
            stepIndex += 1
            phase = .awaitingNextStep
        } else {
            phase = .finished
        }
    }
}
