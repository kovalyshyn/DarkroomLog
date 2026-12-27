import SwiftUI
import SwiftData

// MARK: - Chemistry list

struct ChemistryView: View {
    @Query(sort: \ChemBatch.name) private var batches: [ChemBatch]
    @Environment(\.modelContext) private var context
    @State private var searchText = ""
    @State private var showAddForm = false
    @State private var editingBatch: ChemBatch?

    private var filtered: [ChemBatch] {
        guard !searchText.isEmpty else { return batches }
        let q = searchText.lowercased()
        return batches.filter {
            $0.name.lowercased().contains(q) || $0.notes.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(filtered) { batch in
                    NavigationLink {
                        ChemBatchDetailView(batch: batch)
                    } label: {
                        ChemBatchRow(batch: batch)
                    }
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            batch.usedUnits += 1
                        } label: {
                            Label("+1", systemImage: "plus")
                        }
                        .tint(.blue)

                        Button {
                            batch.mixedOn = Date()
                            batch.usedUnits = 0
                        } label: {
                            Label("Renew", systemImage: "arrow.counterclockwise")
                        }
                        .tint(.orange)
                    }
                    .rowActions(RowActions(
                        edit: { editingBatch = batch },
                        duplicate: { context.insert(batch.duplicated()) },
                        copyText: batch.copySummary,
                        delete: { context.delete(batch) },
                        confirmDelete: String(localized: "Delete \(batch.name)?"),
                        swipeDuplicate: false
                    ))
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, prompt: "Name, notes…")
            .navigationTitle("Chemistry")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showAddForm = true } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("New chemical")
                }
            }
            .darkroomOverflowMenu()
            .overlay {
                if batches.isEmpty {
                    ContentUnavailableView(
                        "No Chemistry",
                        systemImage: "flask",
                        description: Text("Add your first chemical batch.")
                    )
                }
            }
        }
        .sheet(isPresented: $showAddForm) {
            ChemBatchFormSheet(batch: nil)
        }
        .sheet(item: $editingBatch) { batch in
            ChemBatchFormSheet(batch: batch)
        }
    }
}

// MARK: - List row

struct ChemBatchRow: View {
    let batch: ChemBatch

    private var statusText: String {
        switch batch.expiryTier {
        case .expired: return batch.isExpired ? String(localized: "Expired") : String(localized: "Exhausted")
        case .warning: return batch.daysLeft < 14 ? String(localized: "Expires in \(batch.daysLeft)d") : String(localized: "Heavily used")
        case .fresh:   return String(localized: "Until \(batch.expiryDate.formatted(date: .abbreviated, time: .omitted))")
        }
    }

    private var statusA11y: String {
        switch batch.expiryTier {
        case .expired: return String(localized: "Expired or exhausted")
        case .warning: return String(localized: "Needs attention")
        case .fresh:   return String(localized: "Fresh")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(batch.name)
                    .font(.headline)
                Spacer()
                Circle()
                    .fill(batch.statusColor)
                    .frame(width: 8, height: 8)
                    .accessibilityLabel(statusA11y)
            }

            ProgressView(value: min(1.0, batch.usagePercent))
                .tint(batch.statusColor)

            HStack {
                Text("\(batch.usedUnits) / \(batch.maxUnits) rolls")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(statusText)
                    .font(.caption)
                    .foregroundStyle(batch.expiryTier == .fresh ? Color.secondary : batch.statusColor)
            }
        }
        .padding(.vertical, 2)
        .sensoryFeedback(.impact(weight: .light), trigger: batch.usedUnits)
    }
}

// MARK: - Detail view

struct ChemBatchDetailView: View {
    @Bindable var batch: ChemBatch
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var showEdit = false
    @State private var showDeleteConfirm = false

    var body: some View {
        Form {
            // Progress
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(batch.usedUnits)")
                            .font(.system(size: 48, weight: .bold, design: .rounded))
                        Text("/ \(batch.maxUnits) rolls")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(min(1.0, batch.usagePercent) * 100))%")
                            .font(.title2.bold())
                            .foregroundStyle(batch.statusColor)
                    }
                    ProgressView(value: min(1.0, batch.usagePercent))
                        .tint(batch.statusColor)
                        .scaleEffect(x: 1, y: 2, anchor: .center)
                }
                .padding(.vertical, 6)

                // Expiry status
                if batch.isExpired {
                    Label("Expired", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                } else if batch.daysLeft < 14 {
                    Label(
                        "Expires in \(batch.daysLeft) days — \(batch.expiryDate.formatted(date: .abbreviated, time: .omitted))",
                        systemImage: "clock"
                    )
                    .foregroundStyle(.orange)
                } else {
                    Label(
                        "Expires \(batch.expiryDate.formatted(date: .abbreviated, time: .omitted))",
                        systemImage: "calendar"
                    )
                    .foregroundStyle(.secondary)
                }
            }

            // Details
            Section("Details") {
                LabeledContent("Mixed on", value: batch.mixedOn.formatted(date: .long, time: .omitted))
                    .font(.subheadline)
                LabeledContent("Capacity", value: String(localized: "\(batch.maxUnits) rolls"))
                    .font(.subheadline)
                LabeledContent("Shelf life", value: String(localized: "\(batch.expiryMonths) months"))
                    .font(.subheadline)
                if !batch.notes.isEmpty {
                    Text(batch.notes)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            // Actions
            Section {
                Button {
                    batch.usedUnits += 1
                } label: {
                    Label("+1 roll used", systemImage: "plus.circle")
                }

                Button {
                    batch.usedUnits = max(0, batch.usedUnits - 1)
                } label: {
                    Label("−1 roll (correction)", systemImage: "minus.circle")
                }
                .disabled(batch.usedUnits <= 0)
                .foregroundStyle(batch.usedUnits > 0 ? .primary : .secondary)

                Button {
                    batch.mixedOn = Date()
                    batch.usedUnits = 0
                } label: {
                    Label("Renewed — reset to fresh batch", systemImage: "arrow.counterclockwise")
                }
                .foregroundStyle(.orange)
            }

            // Delete
            Section {
                Button {
                    showDeleteConfirm = true
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .foregroundStyle(.red)
            }
        }
        .navigationTitle(batch.name)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.impact(weight: .light), trigger: batch.usedUnits)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { showEdit = true }
            }
        }
        .alert("Delete \(batch.name)?", isPresented: $showDeleteConfirm) {
            Button("Delete", role: .destructive) {
                context.delete(batch)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showEdit) {
            ChemBatchFormSheet(batch: batch)
        }
    }
}

// MARK: - Add / Edit form sheet

struct ChemBatchFormSheet: View {
    let batch: ChemBatch?

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var notes = ""
    @State private var mixedOn = Date()
    @State private var maxUnits = 20
    @State private var expiryMonths = 6

    private var isNew: Bool { batch == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section("Chemical") {
                    TextField("Name (e.g. D76, C-41 Dev…)", text: $name)
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(2...4)
                }
                Section {
                    DatePicker("Mixed on", selection: $mixedOn, displayedComponents: .date)
                    Stepper("Capacity: \(maxUnits) rolls", value: $maxUnits, in: 1...500)
                } header: {
                    Text("Batch")
                } footer: {
                    Text("Number of film rolls this batch can process before exhaustion.")
                        .font(.caption)
                }
                Section("Shelf life after mixing") {
                    Picker("Expires after", selection: $expiryMonths) {
                        Text("1 month").tag(1)
                        Text("3 months").tag(3)
                        Text("6 months").tag(6)
                        Text("9 months").tag(9)
                        Text("12 months").tag(12)
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle(isNew ? "New Chemical" : "Edit Chemical")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let trimmedName = name.trimmingCharacters(in: .whitespaces)
                        let trimmedNotes = notes.trimmingCharacters(in: .whitespaces)
                        if let batch {
                            batch.name = trimmedName
                            batch.notes = trimmedNotes
                            batch.mixedOn = mixedOn
                            batch.maxUnits = maxUnits
                            batch.expiryMonths = expiryMonths
                        } else {
                            let b = ChemBatch(
                                name: trimmedName,
                                notes: trimmedNotes,
                                mixedOn: mixedOn,
                                maxUnits: maxUnits,
                                expiryMonths: expiryMonths
                            )
                            context.insert(b)
                        }
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let batch {
                    name         = batch.name
                    notes        = batch.notes
                    mixedOn      = batch.mixedOn
                    maxUnits     = batch.maxUnits
                    expiryMonths = batch.expiryMonths
                }
            }
        }
    }
}
