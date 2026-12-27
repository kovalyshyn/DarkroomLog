import Observation
import SwiftUI
import Testing
@testable import DarkroomLog

/// A live camera frame must not redraw the whole Meter screen: rebuilding the toolbar
/// interrupted the ISO list while it was open in Zones.
@MainActor
struct MeterViewRefreshTests {
    private final class Flag: @unchecked Sendable { var raised = false }

    private func frame(ev: Double) -> MeterFrame {
        let cell = CellReading(ev100: ev, luminance: 0.18, clippedHigh: false, clippedLow: false)
        return MeterFrame(spot: cell, cells: Array(repeating: cell, count: HexGrid.centers.count), exposureAtLimit: false)
    }

    @Test(arguments: [MeterMode.spot, .zones])
    func liveFrameLeavesScreenBodyAlone(mode: MeterMode) {
        let store = MeterStore()
        store.mode = mode
        let camera = MeterCamera()
        camera.simulate(frame(ev: 10))
        let view = MeterView(store: store, camera: camera)

        let frameChange = Flag()
        withObservationTracking { _ = view.body } onChange: { frameChange.raised = true }
        camera.simulate(frame(ev: 11))
        #expect(!frameChange.raised)
    }
}
