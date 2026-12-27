import AppIntents
import Foundation
import Observation

/// A screen that can be opened from outside the app: Lock Screen, Control Center, Action button, Shortcuts.
/// Compiled into both the app and the widget extension.
nonisolated enum QuickAction: String, AppEnum, CaseIterable {
    case meter, timer, rolls

    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: LocalizedStringResource("Screen", table: "QuickActions")
    )

    static let caseDisplayRepresentations: [QuickAction: DisplayRepresentation] = [
        .meter: DisplayRepresentation(title: LocalizedStringResource("Meter", table: "QuickActions")),
        .timer: DisplayRepresentation(title: LocalizedStringResource("Print Timer", table: "QuickActions")),
        .rolls: DisplayRepresentation(title: LocalizedStringResource("Film Rolls", table: "QuickActions")),
    ]

    private static let scheme = "darkroomlog"

    /// Widgets hand this link to the app that contains them.
    var url: URL { URL(string: "\(Self.scheme)://\(rawValue)")! }

    init?(url: URL) {
        guard url.scheme == Self.scheme, let host = url.host() else { return nil }
        self.init(rawValue: host)
    }
}

/// Carries a requested action to the app's root view.
@MainActor @Observable
final class QuickActionRouter {
    static let shared = QuickActionRouter()

    private(set) var pending: QuickAction?
    /// True while a print or development timer is counting; opening another screen would stop it.
    var isTimerBusy = false

    func request(_ action: QuickAction) { pending = action }

    /// Returns the action to perform, or nil when there is none or a timer must not be interrupted.
    func take() -> QuickAction? {
        defer { pending = nil }
        return isTimerBusy ? nil : pending
    }
}

/// Must belong to both targets: the button lives in the extension, `perform` runs in the app.
struct OpenScreenIntent: AppIntent {
    static let title = LocalizedStringResource("Open Screen", table: "QuickActions")
    static let openAppWhenRun = true

    @Parameter(title: LocalizedStringResource("Screen", table: "QuickActions"))
    var action: QuickAction

    init() {}
    init(_ action: QuickAction) { self.action = action }

    @MainActor func perform() async throws -> some IntentResult {
        QuickActionRouter.shared.request(action)
        return .result()
    }
}
