import SwiftUI
import AVFoundation

/// Film-development timer: runs a roll's steps on `DevTimerEngine` (wall-clock time, "+1 min")
/// and schedules a local notification for the end of the running step while the app is in the background.
struct DevTimerView: View {
    let steps: [DevTimerEngine.Step]

    @State private var engine: DevTimerEngine
    @State private var displayedElapsed: Int = 0
    @State private var timer: Timer? = nil
    @State private var audioPlayer: AVAudioPlayer?
    @State private var bellPlayer: AVAudioPlayer?
    @State private var isAgitating: Bool = false
    @State private var agitationPulse: Double = 0

    @AppStorage("metronomeEnabled") private var metronomeEnabled: Bool = true

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss

    init(steps: [DevTimerEngine.Step]) {
        self.steps = steps
        _engine = State(initialValue: DevTimerEngine(steps: steps))
    }

    /// A step is running, paused, or waiting for a tap to start.
    private var inProgress: Bool {
        switch engine.phase {
        case .running, .paused, .awaitingNextStep: true
        case .idle, .finished: false
        }
    }

    private var currentStepName: String? {
        guard steps.indices.contains(engine.stepIndex) else { return nil }
        let name = steps[engine.stepIndex].name.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    private var stepProgress: Double {
        guard inProgress else { return 0 }
        let target = engine.target(of: engine.stepIndex)
        guard target > 0 else { return 1 }
        return Double(displayedElapsed) / Double(target)
    }

    private var timeColor: Color {
        switch engine.phase {
        case .running: Color.white
        case .paused, .awaitingNextStep: Color.white.opacity(0.45)
        case .idle, .finished: Color.white.opacity(0.35)
        }
    }

    private var hintText: String {
        switch engine.phase {
        case .idle: String(localized: "tap to start")
        case .running: String(localized: "tap to pause · swipe ← to skip")
        case .paused: String(localized: "tap to resume · swipe ← to skip")
        case .awaitingNextStep: String(localized: "tap to start step \(engine.stepIndex + 1) · swipe ← to skip")
        case .finished: String(localized: "done · swipe → to exit")
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                if inProgress {
                    VStack(spacing: 4) {
                        if let name = currentStepName {
                            Text(name)
                                .font(.system(size: 16, weight: .light))
                                .foregroundStyle(Color.white.opacity(0.55))
                        }
                        Text("\(engine.stepIndex + 1) / \(steps.count)")
                            .font(.system(size: 14, weight: .regular))
                            .foregroundStyle(Color.white.opacity(0.4))
                    }
                    .padding(.bottom, 10)
                }

                Text(formattedTime)
                    .font(.system(size: 100, weight: .thin, design: .monospaced))
                    .foregroundStyle(timeColor)
                    .contentTransition(.numericText())
                    .animation(.linear(duration: 0.1), value: displayedElapsed)

                if inProgress {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(Color.white.opacity(0.12))
                                .frame(height: 2)
                            Rectangle()
                                .fill(Color.white.opacity(0.65))
                                .frame(width: geo.size.width * max(0, min(1, stepProgress)), height: 2)
                                .animation(.linear(duration: 1), value: displayedElapsed)
                        }
                    }
                    .frame(height: 2)
                    .padding(.horizontal, 40)
                    .padding(.top, 20)

                    Text("🌀")
                        .font(.system(size: 48))
                        .opacity(isAgitating ? (0.3 + 0.7 * agitationPulse) : 0)
                        .padding(.top, 16)
                        .animation(isAgitating ? nil : .easeOut(duration: 0.3), value: isAgitating)
                }

                Spacer()

                // A Button, so tapping it never reaches the screen-wide tap (pause).
                Button { addMinute() } label: {
                    Text("+1 min")
                        .font(.system(size: 15, weight: .regular))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .overlay(Capsule().stroke(Color.white.opacity(0.25), lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.white.opacity(0.6))
                .opacity(engine.phase == .idle ? 0 : 1)
                .allowsHitTesting(engine.phase != .idle)
                .accessibilityHidden(engine.phase == .idle)
                .padding(.bottom, 16)

                Text(hintText)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.3))
                    .padding(.bottom, 48)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { handleTap() }
        .gesture(
            DragGesture(minimumDistance: 60)
                .onEnded { value in
                    if value.translation.width > 80 {
                        exitTimer()
                    } else if value.translation.width < -80 {
                        skipStep()
                    }
                }
        )
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .ignoresSafeArea(edges: .top)
        .onAppear {
            setupAudio()
            startTicking()
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear {
            stopTicking()
            NotificationManager.shared.cancelDevStepEnd()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            if newPhase == .active {
                NotificationManager.shared.cancelDevStepEnd()
                onTick()
            } else if oldPhase == .active, engine.phase == .running, let end = engine.stepEndDate() {
                NotificationManager.shared.scheduleDevStepEnd(
                    at: end,
                    stepName: currentStepName ?? String(localized: "Step \(engine.stepIndex + 1)")
                )
            }
        }
        .blocksQuickActions(while: inProgress)
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .sensoryFeedback(.impact(weight: .medium), trigger: inProgress)
        .sensoryFeedback(.impact, trigger: engine.stepIndex)
    }

    private var formattedTime: String {
        let m = displayedElapsed / 60
        let s = displayedElapsed % 60
        return String(format: "%02d:%02d", m, s)
    }

    // MARK: - Ticking

    private func startTicking() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            onTick()
        }
    }

    private func stopTicking() {
        timer?.invalidate()
        timer = nil
    }

    private func onTick() {
        let now = Date()
        let events = engine.tick(at: now)
        let ringsBell = events.contains { event in
            switch event {
            case .stepEnded, .minuteBell: true
            case .finished: false
            }
        }
        if ringsBell { playBell() }
        refresh(at: now)
    }

    /// Updates the shown time (metronome on each new second while running) and the agitation indicator.
    private func refresh(at now: Date) {
        let el = engine.elapsed(at: now)
        if el != displayedElapsed {
            displayedElapsed = el
            if engine.phase == .running { playTick() }
        }
        updateAgitation(at: now)
    }

    // MARK: - Controls

    private func handleTap() {
        let now = Date()
        let wasIdle = engine.phase == .idle
        engine.tap(at: now)
        if wasIdle { NotificationManager.shared.requestPermission() }
        if engine.phase == .paused { NotificationManager.shared.cancelDevStepEnd() }
        refresh(at: now)
    }

    private func skipStep() {
        let now = Date()
        switch engine.phase {
        case .running, .paused:
            engine.skip(at: now)
        case .awaitingNextStep:
            // The engine skips only a started step: start the waiting one and end it at once.
            engine.tap(at: now)
            engine.skip(at: now)
        case .idle, .finished:
            return
        }
        playBell()
        NotificationManager.shared.cancelDevStepEnd()
        refresh(at: now)
    }

    private func addMinute() {
        let now = Date()
        engine.addMinute(at: now)
        NotificationManager.shared.cancelDevStepEnd()
        refresh(at: now)
    }

    private func exitTimer() {
        NotificationManager.shared.cancelDevStepEnd()
        dismiss()
    }

    // MARK: - Agitation

    /// The indicator stays as it is while paused; the bell rings when agitation starts after the initial period.
    private func updateAgitation(at now: Date) {
        guard engine.phase != .paused else { return }
        let shouldAgitate = engine.isAgitating(at: now)
        guard shouldAgitate != isAgitating else { return }
        isAgitating = shouldAgitate
        if shouldAgitate {
            if let scheme = steps[engine.stepIndex].agitation,
               engine.elapsed(at: now) > scheme.initialSeconds { playBell() }
            agitationPulse = 0
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) {
                agitationPulse = 1
            }
        } else {
            withAnimation(.easeOut(duration: 0.3)) { agitationPulse = 0 }
        }
    }

    // MARK: - Audio

    private func setupAudio() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: .mixWithOthers)
        try? AVAudioSession.sharedInstance().setActive(true)
        if let url = Bundle.main.url(forResource: "tick", withExtension: "wav") {
            audioPlayer = try? AVAudioPlayer(contentsOf: url)
            audioPlayer?.prepareToPlay()
        }
        if let url = Bundle.main.url(forResource: "bell", withExtension: "wav") {
            bellPlayer = try? AVAudioPlayer(contentsOf: url)
            bellPlayer?.prepareToPlay()
        }
    }

    private func playTick() {
        guard metronomeEnabled else { return }
        if let player = audioPlayer {
            player.currentTime = 0
            player.play()
        } else {
            AudioServicesPlaySystemSound(1104)
        }
    }

    private func playBell() {
        bellPlayer?.currentTime = 0
        bellPlayer?.play()
    }
}
