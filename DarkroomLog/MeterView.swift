import SwiftUI
import UIKit

/// Spot meter tab: round live preview, Measure (button or volume keys), exposure pairs,
/// a ten-reading memory with AVG, and a live zone map.
struct MeterView: View {
    @Bindable var store: MeterStore
    let camera: MeterCamera

    @AppStorage("meterISO") private var iso: Double = 400
    @AppStorage("meterReciprocityOn") private var reciprocityOn = false
    @AppStorage("meterBellowsOn") private var bellowsOn = false
    @AppStorage("meterBellowsFocalLength") private var bellowsFocalLength: Double = 150
    @AppStorage("meterBellowsExtension") private var bellowsExtension: Double = 150
    @AppStorage("meterReciprocityExponent") private var reciprocityExponent: Double = MeterMath.defaultReciprocityExponent
    @AppStorage("meterCalibrationEV") private var calibration: Double = 0
    @AppStorage("meterTeleTrimEV") private var teleTrim: Double = 0
    @AppStorage("meterShowCameraData") private var showCameraData = false
    @AppStorage("selectedTab") private var selectedTabRaw: String = AppTab.darkroom.rawValue
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @State private var isOnScreen = false
    @FocusState private var bellowsFieldFocused: Bool
    /// LOW / OVER shown in place of the EV until the next measurement.
    @State private var warning: String?
    @State private var memoryFullHint = false
    @State private var showISOPicker = false

    private static let previewSize: CGFloat = 300

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: DRSpacing.m) {
                    controls
                    preview
                    readout
                    if showCameraData { MeterCameraData(store: store, camera: camera) }
                    pairStrip
                    if bellowsOn { bellowsRow }
                    memory
                }
                .padding(.horizontal, DRSpacing.l)
                .padding(.vertical, DRSpacing.m)
            }
            .scrollBounceBehavior(.basedOnSize)
            // On the stack's root content, not the stack: pushing Settings/Equipment/About must stop the camera too.
            .onAppear {
                camera.teleTrimEV = MeterMath.normalizedCalibration(teleTrim)
                isOnScreen = true
                syncCamera()
            }
            .onDisappear {
                isOnScreen = false
                syncCamera()
            }
            .safeAreaInset(edge: .bottom) { measureButton }
            .navigationTitle("Meter")
            .navigationBarTitleDisplayMode(.inline)
            .darkroomOverflowMenu()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { isoButton }
            }
        }
        .sheet(isPresented: $showISOPicker) {
            MeterISOPicker(iso: $iso)
                .presentationDetents([.height(300)])
        }
        .onChange(of: scenePhase) { _, _ in syncCamera() }
        .onChange(of: teleTrim) { _, new in camera.teleTrimEV = MeterMath.normalizedCalibration(new) }
        .onChange(of: selectedTabRaw) { _, _ in syncCamera() }
        .onChange(of: store.mode) { _, _ in applyPreferredLens() }
        .onChange(of: camera.lenses) { _, _ in applyPreferredLens() }
    }

    // MARK: - Camera lifecycle

    /// The camera runs only while this tab is the one on screen and the app is active.
    private func syncCamera() {
        let shouldRun = isOnScreen && scenePhase == .active && AppTab.resolve(selectedTabRaw) == .meter
        if shouldRun {
            Task { await camera.start() }
        } else {
            camera.stop()
        }
    }

    /// Spot → tele, Zones → wide, unless a lens was picked by hand for that mode.
    private func applyPreferredLens() {
        guard let lens = store.preferredLens(for: store.mode, in: camera.lenses) else { return }
        camera.selectLens(lens.id)
    }

    // MARK: - Measuring

    private func measure() {
        guard store.beginMeasure() else { return }
        Task {
            let result = store.finishMeasure(await camera.captureFrames())
            warning = nil
            memoryFullHint = false
            switch result {
            case .stored:
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            case .memoryFull:
                memoryFullHint = true
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            case .low:
                warning = String(localized: "LOW")
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            case .over:
                warning = String(localized: "OVER")
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            case .noFrame:
                break
            }
        }
    }

    private var shownFilmEV: Double? {
        store.displayedEV100.map { MeterMath.filmEV(ev100: $0, iso: iso, calibration: calibration) }
    }

    private func evText(_ ev: Double) -> String {
        String(format: "%.1f", ev)
    }

    // MARK: - Sections

    private var isoButton: some View {
        Button { showISOPicker = true } label: {
            Text("ISO \(MeterMath.isoLabel(iso))")
                .font(.headline.monospacedDigit())
        }
        .accessibilityLabel("Film ISO \(MeterMath.isoLabel(iso))")
    }

    private var controls: some View {
        HStack(spacing: DRSpacing.m) {
            Picker("Mode", selection: $store.mode) {
                Text("Spot").tag(MeterMode.spot)
                Text("Zones").tag(MeterMode.zones)
            }
            .pickerStyle(.segmented)
            if camera.lenses.count > 1 {
                Picker("Lens", selection: Binding(
                    get: { camera.selectedLensID ?? "" },
                    set: { id in
                        if let lens = camera.lenses.first(where: { $0.id == id }) { store.pickLens(lens, for: store.mode) }
                        camera.selectLens(id)
                    }
                )) {
                    ForEach(camera.lenses) { Text($0.label).tag($0.id) }
                }
                .pickerStyle(.segmented)
                .fixedSize()
            }
            if let angle = camera.spotAngleDegrees {
                Text(angle < 1.5 ? String(format: "≈%.1f°", angle) : "≈\(Int(angle.rounded()))°")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Spot angle about \(String(format: "%.1f", angle)) degrees")
            }
        }
    }

    @ViewBuilder
    private var preview: some View {
        ZStack {
            Circle().fill(Color.black)
            switch camera.state {
            case .denied:
                VStack(spacing: DRSpacing.m) {
                    Text("Camera access is needed to measure light.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(DRSpacing.xl * 2)
            case .unavailable:
                Text("Camera not available on this device.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .padding(DRSpacing.xl * 2)
            case .idle, .running:
                MeterPreview(session: camera.session,
                             onCaptureEvent: measure,
                             onRotationAngle: { camera.setRotationAngle($0) })
                    .clipShape(Circle())
                if store.mode == .zones { MeterLiveZones(store: store, camera: camera) }
                spotMarker
            }
        }
        .frame(width: Self.previewSize, height: Self.previewSize)
        .accessibilityElement(children: .contain)
    }

    /// The measured circle: 6 % of the preview's diameter, the same fraction the analyser uses.
    private var spotMarker: some View {
        let diameter = Self.previewSize * MeterTuning.spotDiameterFraction
        return Circle()
            .strokeBorder(Color.white, lineWidth: 1.5)
            .background(Circle().strokeBorder(Color.black.opacity(0.6), lineWidth: 3))
            .frame(width: diameter, height: diameter)
            .accessibilityHidden(true)
    }

    private var readout: some View {
        Group {
            if let warning {
                Text(warning).foregroundStyle(.orange)
            } else if let ev = shownFilmEV {
                Text("EV \(evText(ev))")
            } else {
                Text("EV —").foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
        .accessibilityLabel(warning ?? shownFilmEV.map { "EV \(evText($0))" } ?? String(localized: "No reading"))
    }

    private var pairStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(MeterMath.apertures, id: \.label) { aperture in
                    VStack(spacing: DRSpacing.xs) {
                        Text(aperture.label)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(shutterText(for: aperture.value))
                            .font(.title3.weight(.medium).monospacedDigit())
                            // Orange marks a time already lengthened for bellows draw or reciprocity failure.
                            .foregroundStyle(isReciprocityCorrected(for: aperture.value) ? AnyShapeStyle(.orange) : AnyShapeStyle(.primary))
                    }
                    // Exactly five pairs across, so none is cut off at the edges.
                    .containerRelativeFrame(.horizontal, count: 5, spacing: 0)
                    .accessibilityElement(children: .combine)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .defaultScrollAnchor(.center)   // f/5.6 is the middle of the series
    }

    /// Metered time for an aperture, before any reciprocity correction.
    private func meteredSeconds(for aperture: Double) -> Double? {
        guard warning == nil, let ev = shownFilmEV else { return nil }
        return MeterMath.shutterSeconds(aperture: aperture, filmEV: ev)
    }

    private var bellowsStops: Double {
        bellowsOn ? MeterMath.bellowsStops(focalLength: bellowsFocalLength, extension: bellowsExtension) : 0
    }

    /// Time to set on the camera, after bellows and reciprocity corrections.
    private func exposureSeconds(for aperture: Double) -> Double? {
        guard let t = meteredSeconds(for: aperture) else { return nil }
        return MeterMath.exposureSeconds(
            metered: t, bellowsStops: bellowsStops,
            reciprocityExponent: reciprocityOn ? MeterMath.normalizedReciprocityExponent(reciprocityExponent) : nil)
    }

    private func isReciprocityCorrected(for aperture: Double) -> Bool {
        guard let t = meteredSeconds(for: aperture), let corrected = exposureSeconds(for: aperture) else { return false }
        return corrected > t
    }

    private func shutterText(for aperture: Double) -> String {
        exposureSeconds(for: aperture).map(MeterMath.shutterLabel(seconds:)) ?? "—"
    }

    /// Lens focal length and bellows draw, both in mm, with the resulting compensation.
    private var bellowsRow: some View {
        HStack(spacing: DRSpacing.s) {
            Text("Bellows")
                .foregroundStyle(.secondary)
            TextField("Focal", value: $bellowsFocalLength, format: .number)
                .keyboardType(.numberPad)
                .focused($bellowsFieldFocused)
                .multilineTextAlignment(.trailing)
                .frame(width: 56)
                .accessibilityLabel("Focal length in millimetres")
            Image(systemName: "arrow.right")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField("Draw", value: $bellowsExtension, format: .number)
                .keyboardType(.numberPad)
                .focused($bellowsFieldFocused)
                .multilineTextAlignment(.trailing)
                .frame(width: 56)
                .accessibilityLabel("Bellows extension in millimetres")
            Text("mm")
                .foregroundStyle(.secondary)
            Spacer()
            Text(MeterMath.stopsLabel(bellowsStops))
                .foregroundStyle(bellowsStops > 0 ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                .accessibilityLabel("Compensation \(MeterMath.stopsLabel(bellowsStops)) stops")
        }
        .font(.subheadline.monospacedDigit())
        .textFieldStyle(.roundedBorder)
        // The number pad has no return key.
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { bellowsFieldFocused = false }
            }
        }
    }

    private var memory: some View {
        VStack(alignment: .leading, spacing: DRSpacing.s) {
            if store.mode == .zones {
                MeterZoneCounts(store: store, camera: camera)
            } else {
                memoryRow
            }
            HStack {
                if let spread = store.spread {
                    Text("Δ \(evText(spread)) EV")
                        .font(.subheadline.monospacedDigit())
                        .accessibilityLabel("Spread \(evText(spread)) EV")
                }
                Spacer()
                Button("AVG") { store.toggleAverage() }
                    .buttonStyle(.bordered)
                    .tint(store.showingAverage ? .accentColor : .secondary)
                    .disabled(!store.canAverage)
                    .accessibilityLabel("Average")
                    .accessibilityAddTraits(store.showingAverage ? .isSelected : [])
                Button("Clear") {
                    store.clear()
                    warning = nil
                    memoryFullHint = false
                }
                .buttonStyle(.bordered)
                .disabled(store.readings.isEmpty)
            }
            if memoryFullHint {
                Text("Memory full — Clear to continue")
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
    }

    private var memoryRow: some View {
        ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DRSpacing.m) {
                Text("\(store.readings.count)/\(MeterStore.capacity):")
                    .foregroundStyle(.secondary)
                ForEach(Array(store.readings.enumerated()), id: \.offset) { index, ev100 in
                    let isLast = index == store.readings.count - 1
                    Text(evText(MeterMath.filmEV(ev100: ev100, iso: iso, calibration: calibration)))
                        .fontWeight(isLast && !store.showingAverage ? .bold : .regular)
                        .foregroundStyle(isLast && !store.showingAverage ? .primary : .secondary)
                }
            }
            .font(.subheadline.monospacedDigit())
            .id("readings")
        }
        // Keep the newest reading in view once the row outgrows the screen.
        .onChange(of: store.readings.count) { _, _ in
            proxy.scrollTo("readings", anchor: .trailing)
        }
        }
    }

    private var measureButton: some View {
        Button(action: measure) {
            Text("MEASURE")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DRSpacing.s)
        }
        .buttonStyle(.borderedProminent)
        .disabled(camera.state != .running || store.isMeasuring)
        .padding(.horizontal, DRSpacing.l)
        .padding(.vertical, DRSpacing.s)
        .background(.bar)
    }
}

// MARK: - Live parts
// Only these views read `camera.latestFrame`, which changes about five times a second.
// Reading it in MeterView itself would redraw the whole screen, toolbar included, on every frame.

private extension MeterZones {
    /// Every cell against the shown reading (last or AVG), or the live centre before any reading.
    /// Calibration cancels out of a difference, so it is not applied here.
    @MainActor
    static func live(store: MeterStore, camera: MeterCamera) -> [ZoneValue]? {
        guard let frame = camera.latestFrame, let reference = store.referenceEV100(live: frame) else { return nil }
        return values(cells: frame.cells, referenceEV100: reference)
    }
}

private struct MeterLiveZones: View {
    let store: MeterStore
    let camera: MeterCamera

    var body: some View {
        if let values = MeterZones.live(store: store, camera: camera) {
            MeterZonesOverlay(values: values)
        }
    }
}

private struct MeterZoneCounts: View {
    let store: MeterStore
    let camera: MeterCamera

    var body: some View {
        let text = zoneCountText
        ScrollView(.horizontal, showsIndicators: false) {
            Text(text)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityLabel("Cells per stop: \(text)")
    }

    private var zoneCountText: String {
        guard let zoneValues = MeterZones.live(store: store, camera: camera) else { return "—" }
        let counts = MeterZones.counts(zoneValues)
        var parts: [String] = []
        if counts.under > 0 { parts.append("−:\(counts.under)") }
        parts += counts.steps.map { "\(MeterZonesOverlay.label(for: .step($0.step))):\($0.count)" }
        if counts.over > 0 { parts.append("+:\(counts.over)") }
        return parts.joined(separator: "  ")
    }
}

/// Raw camera numbers behind the live reading, for diagnosing calibration.
private struct MeterCameraData: View {
    let store: MeterStore
    let camera: MeterCamera

    var body: some View {
        Text(cameraDataText)
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
    }

    private var cameraDataText: String {
        let measured = store.measuredFrame
        guard let frame = measured ?? camera.latestFrame, let e = frame.exposure else { return "—" }
        var parts = [measured != nil ? "M" : "live", String(format: "f/%.2f", e.aperture),
                     e.duration >= 1 ? String(format: "%.1fs", e.duration) : "1/\(Int((1 / e.duration).rounded()))",
                     "ISO \(Int(e.iso.rounded()))"]
        if let code = frame.spotCode { parts.append("Y \(Int(code.rounded()))") }
        if let code = frame.referenceCode { parts.append("Yc \(Int(code.rounded()))") }
        if let code = frame.frameCode { parts.append("Yf \(Int(code.rounded()))") }
        if let bv = e.brightnessValue { parts.append(String(format: "Bv %.1f", bv)) }
        if e.atLimit { parts.append("LIMIT") }
        return parts.joined(separator: "  ")
    }
}

// MARK: - ISO picker

private struct MeterISOPicker: View {
    @Binding var iso: Double
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Picker("ISO", selection: $iso) {
                ForEach(MeterMath.isoSeries, id: \.self) { Text(MeterMath.isoLabel($0)).tag($0) }
            }
            .pickerStyle(.wheel)
            .navigationTitle("ISO")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
