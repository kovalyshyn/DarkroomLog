import SwiftUI

struct ExposureStepRow: View {
    let index: Int
    @Binding var seconds: Int
    @State private var showPicker = false

    var body: some View {
        HStack {
            Text("Step \(index + 1)")
            Spacer()
            Button { showPicker = true } label: {
                Text(formatExposure(seconds))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            Stepper("", value: $seconds, in: 1...3600)
                .labelsHidden()
        }
        .sheet(isPresented: $showPicker) {
            ExposurePickerSheet(seconds: $seconds)
                .presentationDetents([.height(300)])
        }
    }
}

private struct ExposurePickerSheet: View {
    @Binding var seconds: Int
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 0
    @State private var secs = 0

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                Picker("Minutes", selection: $minutes) {
                    ForEach(0...60, id: \.self) { Text("\($0) min").tag($0) }
                }
                .pickerStyle(.wheel)
                Picker("Seconds", selection: $secs) {
                    ForEach(0...59, id: \.self) { Text("\($0) sec").tag($0) }
                }
                .pickerStyle(.wheel)
            }
            .navigationTitle("Exposure")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        seconds = min(max(minutes * 60 + secs, 1), 3600)
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            minutes = seconds / 60
            secs = seconds % 60
        }
    }
}
