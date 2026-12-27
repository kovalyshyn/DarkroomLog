import SwiftUI
import SwiftData

@Observable
private final class AppModel {
    let container: ModelContainer
    /// True when the on-disk store couldn't be opened and a temporary in-memory
    /// store is in use instead — so we can warn the user rather than crash-loop.
    let storeLoadFailed: Bool

    init() {
        let models = AppSchema.models
        do {
            container = try ModelContainer(for: Schema(models))
            storeLoadFailed = false
            migrateLegacyRollsToDone(context: container.mainContext)
            migratePrintExposures(context: container.mainContext)
            migrateDedupeEquipment(context: container.mainContext)
            migrateSessionPaperToPrints(context: container.mainContext)
            migrateRollLensToFrames(context: container.mainContext)
        } catch {
            // The persistent store is unreadable/corrupt. Fall back to an in-memory
            // store so the app still launches and the user can restore from a backup.
            storeLoadFailed = true
            let config = ModelConfiguration(isStoredInMemoryOnly: true)
            container = try! ModelContainer(for: Schema(models), configurations: config)
        }
    }
}

@main
struct DarkroomLogApp: App {
    @State private var appModel = AppModel()
    @State private var showStoreError = false
    @State private var showQuickTimer = false
    private let quickActions = QuickActionRouter.shared
    /// Owned here so meter readings survive tab switches; they are never written to disk.
    @State private var meterStore = MeterStore()
    @State private var meterCamera = MeterCamera()
    @AppStorage("forceDarkMode") private var forceDarkMode: Bool = false

    @AppStorage("selectedTab") private var selectedTabRaw: String = AppTab.darkroom.rawValue

    private var selectedTab: Binding<AppTab> {
        Binding(
            get: { AppTab.resolve(selectedTabRaw) },
            set: { selectedTabRaw = $0.rawValue }
        )
    }

    init() {
        _ = NotificationManager.shared
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: selectedTab) {
                Tab("Darkroom", systemImage: "photo.stack", value: AppTab.darkroom) {
                    SessionListView()
                }
                Tab("Light Table", systemImage: "film", value: AppTab.lightTable) {
                    FilmRollListView()
                }
                Tab("Chemistry", systemImage: "flask", value: AppTab.chemistry) {
                    ChemistryView()
                }
                Tab("Meter", systemImage: DRIcon.meter, value: AppTab.meter) {
                    MeterView(store: meterStore, camera: meterCamera)
                }
            }
            .preferredColorScheme(forceDarkMode ? .dark : nil)
            .fullScreenCover(isPresented: $showQuickTimer) { TimerView() }
            .onOpenURL { url in
                if let action = QuickAction(url: url) { quickActions.request(action) }
            }
            .onChange(of: quickActions.pending, initial: true) { _, pending in
                if pending != nil, let action = quickActions.take() { open(action) }
            }
            .onAppear { showStoreError = appModel.storeLoadFailed }
            .alert("Couldn't open your data", isPresented: $showStoreError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your saved data couldn't be loaded, so a temporary database is in use. Restore from a backup in Settings to recover it. Changes made now won't be saved.")
            }
        }
        .modelContainer(appModel.container)
    }

    /// The timer covers the whole app, so an open session or roll stays where it was.
    private func open(_ action: QuickAction) {
        switch action {
        case .meter: selectedTabRaw = AppTab.meter.rawValue
        case .timer: selectedTabRaw = AppTab.darkroom.rawValue
        case .rolls: selectedTabRaw = AppTab.lightTable.rawValue
        }
        // No slide-in: in the dark the light list behind the timer should not flash.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            // SwiftUI can't present over another window: the flag would stay true with no timer on screen.
            // An open form may hold unsaved input, so it stays and the timer is not shown.
            showQuickTimer = action == .timer && (showQuickTimer || !hasOpenWindow)
        }
    }

    /// True while a sheet or a full-screen view is presented anywhere in the app.
    private var hasOpenWindow: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
            .contains { $0.presentedViewController != nil }
    }
}
