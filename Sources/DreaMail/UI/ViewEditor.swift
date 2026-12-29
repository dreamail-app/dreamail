import SwiftUI

/// Create/edit a custom saved view.
struct ViewEditor: View {
    @Environment(MailStore.self) var store
    @Environment(\.dismiss) private var dismiss
    @State var view: SavedView
    /// The picked label, by name: Gmail's ids repeat across accounts.
    @State private var labelName: String?

    private let categories: [(String?, String)] = [
        (nil, "Any"),
        ("CATEGORY_PROMOTIONS", "Promotions"),
        ("CATEGORY_SOCIAL", "Social"),
        ("CATEGORY_UPDATES", "Updates"),
        ("CATEGORY_FORUMS", "Forums"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("View name", text: $view.name)

                Picker("Account", selection: $view.accountId) {
                    if store.unifiedInboxEnabled {
                        Text("All accounts").tag(String?.none)
                    }
                    ForEach(store.accounts) { Text($0.id).tag(String?.some($0.id)) }
                }
                    .accentTextTint()

                Picker("Label", selection: Binding(get: { pickedLabel?.name ?? labelName },
                                                   set: { labelName = $0 })) {
                    Text("Any").tag(String?.none)
                    // A view saved from Sent holds the SENT system label,
                    // which is not a user label; keep a row for the selection.
                    if let labelName, pickedLabel == nil {
                        Text(labelName).tag(String?.some(labelName))
                    }
                    ForEach(allLabels) { label in
                        Text(label.name).tag(String?.some(label.name))
                    }
                }
                    .accentTextTint()

                Picker("Category", selection: $view.category) {
                    ForEach(categories, id: \.0) { value, name in
                        Text(name).tag(value)
                    }
                }
                    .accentTextTint()

                TextField("From contains", text: $view.senderContains, prompt: Text("e.g. angellist.com or Rohan"))

                Toggle("Unread only", isOn: $view.unreadOnly)
                Toggle("Starred only", isOn: $view.starredOnly)
                Toggle("Has attachment", isOn: $view.hasAttachmentOnly)
                Toggle("Include archived", isOn: $view.showArchived)
                Toggle("Exclude Promotions & Social", isOn: $view.excludePromotions)
            }
            .formStyle(.grouped)

            HStack {
                if view.id != nil {
                    Button("Delete", role: .destructive) {
                        store.deleteView(view)
                        dismiss()
                    }
                        .accentTextTint()
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accentTextTint()
                Button("Save View") {
                    if let pickedLabel { view.setLabel(pickedLabel) }
                    if labelName == nil { view.labelId = nil }
                    store.saveView(view)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(view.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding()
        }
        .frame(width: 420, height: 480)
        .onAppear {
            labelName = view.labelName(in: store.labelsByAccount.values.flatMap { $0 })
            // No "All accounts" choice while the unified inbox is off.
            if !store.unifiedInboxEnabled, view.accountId == nil {
                view.accountId = UnifiedInbox.accountForNewView(
                    requested: nil, enabled: false, active: store.activeAccountId,
                    railOrder: store.accounts.map(\.id))
            }
        }
        .onChange(of: view.accountId) {
            // The new account has no such label. Every account has Sent.
            if pickedLabel == nil, labelName != SavedViewBase.unlistedLabelTitle("SENT") { labelName = nil }
        }
    }

    /// The labels of the view's account, or of every account.
    private var allLabels: [LabelRow] {
        LabelRow.byName(view.accountId.map { store.userLabels(forAccount: $0) }
            ?? store.labelsByAccount.values.flatMap { $0 })
    }

    private var pickedLabel: LabelRow? {
        labelName.flatMap { name in allLabels.first { $0.isNamed(name) } }
    }
}
