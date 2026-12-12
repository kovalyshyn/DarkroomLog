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
            .onAppear { showStoreError = appModel.storeLoadFailed }
            .alert("Couldn't open your data", isPresented: $showStoreError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your saved data couldn't be loaded, so a temporary database is in use. Restore from a backup in Settings to recover it. Changes made now won't be saved.")
            }
        }
        .modelContainer(appModel.container)
    }
}
