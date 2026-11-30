import Foundation
import SwiftData
@testable import DarkroomLog

/// Containers created for tests, kept alive for the whole test run so a returned
/// context never outlives its container.
@MainActor private var liveTestContainers: [ModelContainer] = []

/// A fresh in-memory SwiftData context with the app's full schema.
@MainActor
func makeTestContext() throws -> ModelContext {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try ModelContainer(for: Schema(AppSchema.models), configurations: config)
    liveTestContainers.append(container)
    return container.mainContext
}

/// An empty `UserDefaults` in its own uniquely named suite, so tests never touch
/// `.standard` or each other's flags.
func makeTestDefaults() -> UserDefaults {
    let suiteName = "DarkroomLogTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return defaults
}
