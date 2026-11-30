import SwiftUI

struct FrameGroupFormView: View {
    @Environment(\.dismiss) private var dismiss

    var isNew: Bool = true
    var initial: (from: Int?, to: Int?, lens: String, filter: String, notes: String)
    var onSave: (_ from: Int?, _ to: Int?, _ lens: String, _ filter: String, _ notes: String) -> Void

    @State private var allFrames = false
    @State private var from = 1
    @State private var to = 1
    @State private var lens = ""
    @State private var filter = ""
    @State private var notes = ""
    @State private var pickingLens = false
    @State private var pickingFilter = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Frames") {
                    Toggle("All frames", isOn: $allFrames.animation())
                    if !allFrames {
                        Stepper("From: \(from)", value: $from, in: 1...99)
                            .onChange(of: from) { _, f in if to < f { to = f } }
                        Stepper("To: \(to)", value: $to, in: from...99)
                    }
                }
                Section("Optics") {
                    EquipmentRow(label: "Lens", value: lens) { pickingLens = true }
                    EquipmentRow(label: "Filter", value: filter) { pickingFilter = true }
                }
                Section("Notes") {
                    TextField("Notes...", text: $notes, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(isNew ? "New Frames" : "Edit Frames")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(allFrames ? nil : from, allFrames ? nil : to, lens, filter,
                               notes.trimmingCharacters(in: .whitespaces))
                        dismiss()
                    }
                }
            }
            .onAppear {
                allFrames = initial.from == nil && initial.to == nil
                from = initial.from ?? 1
                to = max(initial.to ?? from, from)
                lens = initial.lens
                filter = initial.filter
                notes = initial.notes
            }
            .sheet(isPresented: $pickingLens) { EquipmentPickerView(type: .lens, selection: $lens) }
            .sheet(isPresented: $pickingFilter) { EquipmentPickerView(type: .filter, selection: $filter) }
        }
    }
}
