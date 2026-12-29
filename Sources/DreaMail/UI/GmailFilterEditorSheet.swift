import SwiftUI

/// What the Gmail filters pane is editing: a new filter (`original` nil) or
/// an existing one.
struct GmailFilterEditTarget: Identifiable {
    let id = UUID()
    let accountId: String
    let original: GFilter?
    /// A new filter's criteria to start from ("Filter messages like this").
    var prefill: GmailFilterDraft? = nil
}

/// Gmail Web's filter dialog: criteria, a live preview over local mail, then
/// actions. Forwarding is not offered (it needs another Google permission).
struct GmailFilterEditorSheet: View {
    @Environment(MailStore.self) var store
    @Environment(\.dismiss) private var dismiss
    let target: GmailFilterEditTarget

    private enum PreviewState: Equatable {
        case none
        case result(GmailFilterPreview.Result)
        case failed
    }

    @State private var draft = GmailFilterDraft()
    @State private var saving = false
    @State private var error: String?
    @State private var preview: PreviewState = .none
    @State private var confirming = false
    /// Gmail Web's "Also apply filter to N matching conversations", off by default.
    @State private var alsoApply = false
    /// Conversations the criteria find on Gmail; nil while counting or when
    /// the count failed.
    @State private var matchCount: (count: Int, more: Bool)?
    /// The edit reached Gmail but left the original behind: saving again
    /// would add a third filter.
    @State private var finished = false

    init(target: GmailFilterEditTarget) {
        self.target = target
        _draft = State(initialValue: target.original.map(GmailFilterDraft.init)
            ?? target.prefill ?? GmailFilterDraft())
    }

    /// Compared as drafts: Gmail's label order and empty fields differ from
    /// a re-encoding of the same filter.
    private var unchanged: Bool {
        guard let original = target.original else { return false }
        return draft == GmailFilterDraft(original)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(target.original == nil ? "New filter" : "Edit filter")
                .font(.headline)
                .padding([.horizontal, .top], 20)
            Form {
                Section("Criteria") {
                    TextField("From", text: $draft.from)
                    TextField("To", text: $draft.to)
                    TextField("Subject", text: $draft.subject)
                    TextField("Has the words", text: $draft.hasWords)
                    TextField("Doesn't have", text: $draft.doesNotHave)
                    HStack {
                        Text("Size")
                        Picker("Size comparison", selection: $draft.sizeComparison) {
                            Text("greater than").tag(GmailFilterDraft.SizeComparison.larger)
                            Text("less than").tag(GmailFilterDraft.SizeComparison.smaller)
                        }
                        .labelsHidden().fixedSize()
                        .accentTextTint()
                        TextField("Size", text: $draft.sizeValue, prompt: Text("Any"))
                            .labelsHidden().frame(width: 70)
                        Picker("Size unit", selection: $draft.sizeUnit) {
                            ForEach(GmailFilterDraft.SizeUnit.allCases, id: \.self) {
                                Text($0.title).tag($0)
                            }
                        }
                        .labelsHidden().fixedSize()
                        .accentTextTint()
                    }
                    Toggle("Has attachment", isOn: $draft.hasAttachment)
                }
                Section("Matching mail on this Mac") { previewView }
                Section("Actions") {
                    Toggle("Skip the Inbox (Archive it)", isOn: $draft.skipInbox)
                        .accessibilityIdentifier("filterSkipInbox")
                    Toggle("Mark as read", isOn: $draft.markRead)
                    Toggle("Star it", isOn: $draft.star)
                    Picker("Apply the label", selection: $draft.labelId) {
                        Text("None").tag(String?.none)
                        ForEach(store.userLabels(forAccount: target.accountId)) { label in
                            Text(label.name).tag(Optional(label.gmailLabelId))
                        }
                        if let id = draft.labelId,
                           !store.userLabels(forAccount: target.accountId)
                               .contains(where: { $0.gmailLabelId == id }) {
                            Text(store.labelName(id, account: target.accountId) ?? id)
                                .tag(Optional(id))
                        }
                    }
                        .accentTextTint()
                    Toggle("Delete it", isOn: $draft.delete)
                    Toggle("Never send it to Spam", isOn: $draft.neverSpam)
                    Picker("Importance", selection: $draft.importance) {
                        Text("Leave as is").tag(GmailFilterDraft.Importance.unchanged)
                        Text("Always mark it as important").tag(GmailFilterDraft.Importance.always)
                        Text("Never mark it as important").tag(GmailFilterDraft.Importance.never)
                    }
                        .accentTextTint()
                    Picker("Categorize as", selection: $draft.category) {
                        Text("None").tag(String?.none)
                        ForEach(GmailFilterDraft.categories, id: \.id) { category in
                            Text(category.title).tag(Optional(category.id))
                        }
                    }
                        .accentTextTint()
                    if draft.hasHiddenActions {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Also: " + phraseList(hiddenActionPhrases))
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("filterHiddenActions")
                            Spacer()
                            Button("Remove") { draft.dropHiddenActions() }
                                .font(.caption)
                                .help("Stop applying these actions when the filter is saved")
                                .accentTextTint()
                        }
                    }
                    if draft.excludeChats == true {
                        Text("Also: leaves chats out (set in Gmail).")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let forward = draft.forward {
                        Label("Forwards to \(forward). Edit forwarding in Gmail.",
                              systemImage: "arrowshape.turn.up.right")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(saving || finished)
            footer
        }
        .frame(width: 520, height: 640)
        .interactiveDismissDisabled(saving)
        .task(id: draft.criteria) { await refreshPreview() }
        .confirmationDialog("Save this filter?", isPresented: $confirming) {
            Button(target.original == nil ? "Create filter" : "Save", role: .destructive) {
                Task { await save() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("For \(target.accountId), Gmail will do this to every new message that matches: \(phraseList(actionPhrases))."
                 + (applying ? " It will also do it now to the conversations that already match." : ""))
        }
    }

    /// The box is ticked and the actions change existing mail ("Never send
    /// it to Spam" alone does not).
    private var applying: Bool {
        alsoApply && matchCount?.count != 0 && GmailFilterApply.change(for: draft.action) != nil
    }

    private var actionPhrases: [GmailFilterDisplay.Phrase] {
        GmailFilterDisplay.actionPhrases(
            for: GFilter(id: "", criteria: draft.criteria, action: draft.action)
        ) { store.labelName($0, account: target.accountId) }
    }

    private var hiddenActionPhrases: [GmailFilterDisplay.Phrase] {
        let action = GFilter.Action(
            addLabelIds: draft.keptAddLabelIds.isEmpty ? nil : draft.keptAddLabelIds,
            removeLabelIds: draft.keptRemoveLabelIds.isEmpty ? nil : draft.keptRemoveLabelIds,
            forward: nil)
        return GmailFilterDisplay.actionPhrases(for: GFilter(id: "", criteria: nil, action: action)) {
            store.labelName($0, account: target.accountId)
        }
    }

    private func phraseList(_ phrases: [GmailFilterDisplay.Phrase]) -> String {
        phrases.map { $0.plain + $0.value }.joined(separator: ", ")
    }

    @ViewBuilder
    private var previewView: some View {
        switch preview {
        case .result(let preview):
            if preview.matchCount == 0 {
                Text("None of the \(preview.scanned) most recent received messages match.")
                    .font(.caption).foregroundStyle(.secondary)
            } else {
                Text("\(preview.matchCount) of the \(preview.scanned) most recent received messages match.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(preview.hits) { hit in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hit.subject.isEmpty ? "(no subject)" : hit.subject)
                            .lineLimit(1)
                        Text(hit.from).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            if preview.sizeNotChecked {
                Text("Message sizes aren't stored on this Mac, so a size criterion matches nothing here; Gmail still applies it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Approximate: Gmail applies its own search rules.")
                .font(.caption).foregroundStyle(.secondary)
        case .failed:
            Label("Couldn't read the mail on this Mac for the preview.",
                  systemImage: "exclamationmark.triangle")
                .font(.caption).foregroundStyle(.secondary)
        case .none:
            Text("Add a criterion to see which messages match.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let message = error ?? draft.problem {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("filterEditorMessage")
            }
            HStack {
                Toggle(GmailFilterApply.checkboxTitle(count: matchCount?.count,
                                                      more: matchCount?.more ?? false),
                       isOn: $alsoApply)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                    .disabled(saving || finished || GmailFilterApply.change(for: draft.action) == nil
                              || matchCount?.count == 0)
                    .accessibilityIdentifier("filterAlsoApply")
                if saving { ProgressView().controlSize(.small) }
                Spacer()
                Button(finished ? "Close" : "Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accentTextTint()
                    .disabled(saving)
                Button(target.original == nil ? "Create filter" : "Save") {
                    if draft.needsConfirmation {
                        confirming = true
                    } else {
                        Task { await save() }
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(saving || finished || draft.problem != nil || unchanged)
            }
        }
        .padding(20)
    }

    private func refreshPreview() async {
        // Debounce typing; `.task(id:)` cancels this when criteria change again.
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled else { return }
        let criteria = draft.criteria
        let empty = criteria.from == nil && criteria.to == nil && criteria.subject == nil
            && criteria.query == nil && criteria.negatedQuery == nil
            && criteria.hasAttachment == nil && criteria.size == nil
        matchCount = nil
        guard !empty else {
            preview = .none
            return
        }
        let state: PreviewState
        do {
            let result = try await store.previewFilter(criteria, account: target.accountId)
            state = .result(result)
        } catch {
            state = .failed
        }
        guard !Task.isCancelled else { return }
        preview = state
        let count = try? await store.countFilterMatches(criteria, account: target.accountId)
        guard !Task.isCancelled else { return }
        matchCount = count
    }

    private func save() async {
        guard draft.problem == nil, !saving else { return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            if let original = target.original {
                try await store.replaceFilter(original, with: draft, account: target.accountId)
            } else {
                try await store.createFilter(draft, account: target.accountId)
            }
            if applying { store.applyFilterToExisting(draft, account: target.accountId) }
            dismiss()
        } catch {
            if case GmailFilterError.oldFilterKept = error { finished = true }
            self.error = error.localizedDescription
        }
    }
}
