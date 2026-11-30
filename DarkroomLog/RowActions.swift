import SwiftUI
import UIKit

/// §8: one standard for row actions in every list. A nil action hides its entry.
struct RowActions {
    var edit: (() -> Void)? = nil
    var duplicate: (() -> Void)? = nil
    var copyText: String? = nil
    var delete: (() -> Void)? = nil
    var confirmDelete: String? = nil      // non-empty → confirmation dialog with this title
    var swipeDuplicate: Bool = true       // false for Chemistry (leading swipe keeps +1 / Renew)
}

extension View {
    /// Context menu (Edit, Duplicate, Copy, Delete), swipe left = Delete,
    /// swipe right = Duplicate (unless `swipeDuplicate` is false).
    func rowActions(_ actions: RowActions) -> some View {
        modifier(RowActionsModifier(actions: actions))
    }
}

private struct RowActionsModifier: ViewModifier {
    let actions: RowActions
    @State private var confirmingDelete = false

    private var needsConfirmation: Bool {
        !(actions.confirmDelete ?? "").isEmpty
    }

    private func requestDelete() {
        if needsConfirmation {
            confirmingDelete = true
        } else {
            actions.delete?()
        }
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        let base = content
            .contextMenu {
                if let edit = actions.edit {
                    Button(action: edit) {
                        Label("Edit", systemImage: "pencil")
                    }
                }
                if let duplicate = actions.duplicate {
                    Button(action: duplicate) {
                        Label("Duplicate", systemImage: "plus.square.on.square")
                    }
                }
                if let text = actions.copyText {
                    Button {
                        UIPasteboard.general.string = text
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                }
                if actions.delete != nil {
                    Divider()
                    Button(role: .destructive) {
                        requestDelete()
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: !needsConfirmation) {
                if actions.delete != nil {
                    if needsConfirmation {
                        // Not `.destructive`: that role makes the list animate the row away
                        // before the user has confirmed.
                        Button {
                            requestDelete()
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                        .tint(.red)
                    } else {
                        Button(role: .destructive) {
                            requestDelete()
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
                }
            }
            .confirmationDialog(
                actions.confirmDelete ?? "",
                isPresented: $confirmingDelete,
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) { actions.delete?() }
                Button("Cancel", role: .cancel) {}
            }

        if actions.swipeDuplicate, let duplicate = actions.duplicate {
            base.swipeActions(edge: .leading) {
                Button(action: duplicate) {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                .tint(.indigo)
            }
        } else {
            base
        }
    }
}
