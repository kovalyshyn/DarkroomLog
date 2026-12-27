import SwiftUI
import SwiftData

struct SessionDetailView: View {
    @Environment(\.modelContext) private var context
    @Bindable var session: Session
    @State private var showAddPrint = false
    @State private var showEditSession = false

    var sortedPrints: [Print] {
        session.prints.sorted { $0.createdAt < $1.createdAt }
    }

    var body: some View {
        Form {
            Section("Equipment") {
                equipmentRow("Enlarger",  value: session.enlarger)
                equipmentRow("Lens",      value: session.lens)
                equipmentRow("Paper",     value: session.paper)
                equipmentRow("Developer", value: session.developer)
            }

            if !session.comment.isEmpty {
                Section("Comment") {
                    Text(session.comment)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Prints") {
                ForEach(sortedPrints) { entry in
                    // No Edit: the print screen itself edits live (§8 exception).
                    NavigationLink(destination: PrintDetailView(print: entry)) {
                        PrintRowView(print: entry)
                    }
                    .rowActions(RowActions(
                        duplicate: { duplicatePrint(entry) },
                        copyText: entry.copySummary,
                        delete: { context.delete(entry) },
                        confirmDelete: String(localized: "Delete this print?")
                    ))
                }

                Button {
                    showAddPrint = true
                } label: {
                    Label("Add Print", systemImage: "plus")
                }
            }
        }
        .navigationTitle(session.name.isEmpty ? String(localized: "Session") : session.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink(destination: TimerView()) {
                    Image(systemName: "timer")
                }
                .accessibilityLabel("Timer")
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { showEditSession = true }
            }
        }
        .sheet(isPresented: $showAddPrint) {
            AddPrintView(session: session)
        }
        .sheet(isPresented: $showEditSession) {
            SessionFormView(session: session)
        }
    }

    @ViewBuilder
    private func equipmentRow(_ label: LocalizedStringKey, value: String) -> some View {
        LabeledContent(label, value: value.isEmpty ? "—" : value)
            .font(.subheadline)
    }

    private func duplicatePrint(_ original: Print) {
        let copy = original.duplicated()
        copy.session = session
        session.prints.append(copy)
        context.insert(copy)
    }
}

struct PrintRowView: View {
    let print: Print

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let data = print.photoData, let uiImage = UIImage(data: data) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.15))
                        .overlay(
                            Image(systemName: "photo")
                                .foregroundStyle(.tertiary)
                                .font(.system(size: 16))
                        )
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                let times = print.exposureTimes
                let timeStr = times.isEmpty ? formatExposure(print.exposureSeconds) : formatExposures(times)
                HStack {
                    Text(print.name.isEmpty ? timeStr : print.name)
                        .font(.headline)
                    Spacer()
                    if print.rating > 0 {
                        StarRatingDisplay(rating: print.rating)
                    }
                }
                if !print.name.isEmpty {
                    Text(timeStr)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !print.aperture.isEmpty {
                    Text(print.aperture)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !print.paper.isEmpty && print.paper != print.session?.paper {
                    Text(print.paper)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Text(print.createdAt.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
    }
}
