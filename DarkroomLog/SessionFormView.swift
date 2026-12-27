import SwiftUI
import SwiftData

/// New / edit session. All fields are a local draft; the model changes only on Create/Save.
struct SessionFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var session: Session? = nil

    @State private var name: String
    @State private var date: Date
    @State private var enlarger: String
    @State private var lens: String
    @State private var paper: String
    @State private var developer: String
    @State private var comment: String

    @State private var pickingEnlarger = false
    @State private var pickingLens = false
    @State private var pickingPaper = false
    @State private var pickingDeveloper = false

    init(session: Session? = nil) {
        self.session = session
        _name      = State(initialValue: session?.name ?? "")
        _date      = State(initialValue: session?.date ?? Date())
        _enlarger  = State(initialValue: session?.enlarger ?? "")
        _lens      = State(initialValue: session?.lens ?? "")
        _paper     = State(initialValue: session?.paper ?? "")
        _developer = State(initialValue: session?.developer ?? "")
        _comment   = State(initialValue: session?.comment ?? "")
    }

    private var isNew: Bool { session == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Session") {
                    TextField("e.g. Portraits — March 2026", text: $name)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }

                Section {
                    EquipmentRow(label: "Enlarger",  value: enlarger)  { pickingEnlarger = true }
                    EquipmentRow(label: "Lens",      value: lens)      { pickingLens = true }
                    EquipmentRow(label: "Paper",     value: paper)     { pickingPaper = true }
                    EquipmentRow(label: "Developer", value: developer) { pickingDeveloper = true }
                } header: {
                    Text("Equipment")
                } footer: {
                    Text("Paper is the default for new prints")
                }

                Section("Comment") {
                    TextField("Notes on the session…", text: $comment, axis: .vertical)
                        .lineLimit(3...6)
                }
            }
            .navigationTitle(isNew ? "New Session" : "Edit Session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isNew ? "Create" : "Save") { save() }
                        .disabled(isNew && name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .sheet(isPresented: $pickingEnlarger)  { EquipmentPickerView(type: .enlarger,  selection: $enlarger) }
            .sheet(isPresented: $pickingLens)      { EquipmentPickerView(type: .lens,      selection: $lens) }
            .sheet(isPresented: $pickingPaper)     { EquipmentPickerView(type: .paper,     selection: $paper) }
            .sheet(isPresented: $pickingDeveloper) { EquipmentPickerView(type: .developer, selection: $developer) }
        }
    }

    private func save() {
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        let trimmedComment = comment.trimmingCharacters(in: .whitespaces)
        if let s = session {
            s.name = trimmedName
            s.date = date
            s.enlarger = enlarger
            s.lens = lens
            s.paper = paper
            s.developer = developer
            s.comment = trimmedComment
        } else {
            let s = Session(
                name: trimmedName,
                enlarger: enlarger,
                lens: lens,
                paper: paper,
                developer: developer,
                comment: trimmedComment
            )
            s.date = date
            context.insert(s)
        }
        dismiss()
    }
}

struct EquipmentRow: View {
    let label: LocalizedStringKey
    let value: String
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack {
                Text(label).foregroundStyle(.primary)
                Spacer()
                Text(value.isEmpty ? String(localized: "Select…") : value)
                    .foregroundStyle(value.isEmpty ? .tertiary : .secondary)
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.quaternary)
            }
        }
    }
}
