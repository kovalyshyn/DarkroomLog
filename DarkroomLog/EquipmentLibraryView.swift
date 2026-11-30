import SwiftUI
import SwiftData

// MARK: - Library root (category list)

struct EquipmentLibraryView: View {
    @Query private var allEquipment: [Equipment]

    private func count(for type: EquipmentType) -> Int {
        allEquipment.filter { $0.category == type.rawValue }.count
    }

    var body: some View {
        List {
            ForEach(EquipmentType.allCases, id: \.rawValue) { type in
                NavigationLink(destination: EquipmentCategoryView(type: type)) {
                    HStack {
                        Text(type.pluralLabel)
                        Spacer()
                        let n = count(for: type)
                        if n > 0 {
                            Text("\(n)")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Equipment")
        .navigationBarTitleDisplayMode(.large)
    }
}

// MARK: - Category detail (items list)

struct EquipmentCategoryView: View {
    let type: EquipmentType
    @Environment(\.modelContext) private var context
    @Query private var allEquipment: [Equipment]

    @State private var newName = ""
    @State private var showingAdd = false
    @State private var editingItem: Equipment?
    @State private var editName = ""
    @State private var showingDuplicateName = false

    private var store: EquipmentStore { EquipmentStore(context: context) }

    private var items: [Equipment] {
        allEquipment.filter { $0.category == type.rawValue }.sorted { $0.name < $1.name }
    }

    var body: some View {
        List {
            ForEach(items) { item in
                // No detail screen: tap = Edit (§8).
                Button { startEditing(item) } label: {
                    Text(item.name)
                }
                .foregroundStyle(.primary)
                .rowActions(RowActions(
                    edit: { startEditing(item) },
                    duplicate: {
                        if let copy = try? store.duplicate(item) { startEditing(copy) }
                    },
                    copyText: item.name,
                    delete: { context.delete(item) }
                ))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(type.pluralLabel)
        .navigationBarTitleDisplayMode(.large)
        .overlay {
            if items.isEmpty {
                ContentUnavailableView(
                    "No \(type.pluralLabel)",
                    systemImage: "tray",
                    description: Text("Tap + to add your first item.")
                )
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showingAdd = true } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .alert("New \(type.label)", isPresented: $showingAdd) {
            TextField("Name", text: $newName)
            Button("Add") {
                do {
                    try store.add(newName, type: type)
                } catch EquipmentError.duplicate {
                    showingDuplicateName = true
                } catch {}
                newName = ""
            }
            Button("Cancel", role: .cancel) { newName = "" }
        }
        .alert(
            "Edit \(editingItem?.name ?? "")",
            isPresented: Binding(get: { editingItem != nil }, set: { if !$0 { editingItem = nil } })
        ) {
            TextField("Name", text: $editName)
            Button("Save") {
                if let item = editingItem {
                    do {
                        try store.rename(item, to: editName)
                    } catch EquipmentError.duplicate {
                        showingDuplicateName = true
                    } catch {}
                }
                editingItem = nil
            }
            Button("Cancel", role: .cancel) { editingItem = nil }
        }
        .duplicateEquipmentNameAlert(isPresented: $showingDuplicateName)
    }

    private func startEditing(_ item: Equipment) {
        editName = item.name
        editingItem = item
    }
}

extension View {
    /// Shown when adding or renaming equipment would clash with an existing name (§7.2).
    func duplicateEquipmentNameAlert(isPresented: Binding<Bool>) -> some View {
        alert("An item with this name already exists", isPresented: isPresented) {
            Button("OK", role: .cancel) {}
        }
    }
}

// MARK: - Picker (select inside a form)

struct EquipmentPickerView: View {
    let type: EquipmentType
    @Binding var selection: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query private var allEquipment: [Equipment]

    @State private var newName = ""
    @State private var showingAdd = false
    @State private var showingDuplicateName = false

    private var items: [Equipment] {
        allEquipment.filter { $0.category == type.rawValue }.sorted { $0.name < $1.name }
    }

    var body: some View {
        NavigationStack {
            List {
                Button {
                    selection = ""
                    dismiss()
                } label: {
                    HStack {
                        Text("None").foregroundStyle(.secondary)
                        Spacer()
                        if selection.isEmpty {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                }
                .foregroundStyle(.primary)

                ForEach(items) { item in
                    Button {
                        selection = item.name
                        dismiss()
                    } label: {
                        HStack {
                            Text(item.name)
                            Spacer()
                            if selection == item.name {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                }
            }
            .navigationTitle(type.pluralLabel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showingAdd = true } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .alert("New \(type.label)", isPresented: $showingAdd) {
                TextField("Name", text: $newName)
                Button("Add") {
                    do {
                        let item = try EquipmentStore(context: context).add(newName, type: type)
                        selection = item.name
                        dismiss()
                    } catch EquipmentError.duplicate {
                        showingDuplicateName = true
                    } catch {}
                    newName = ""
                }
                Button("Cancel", role: .cancel) { newName = "" }
            }
            .duplicateEquipmentNameAlert(isPresented: $showingDuplicateName)
        }
    }
}
