import AppKit
import SwiftUI

/// Gmail's attachment strip under a message: a header line ("N
/// attachments", "Add to Drive" and download-all on its right), then
/// fixed-width tiles that wrap onto new rows. "Add to Drive" (DEC-209)
/// saves every file; each tile's hover adds one. Once saved, the header
/// reads "Added to Drive", the tile's Drive button becomes a folder that
/// opens the Move sheet, and a popover offers "Organize".
struct MessageAttachmentStrip: View {
    @Environment(MailStore.self) private var store
    let message: Message
    let attachments: [AttachmentRow]
    let iconName: (String) -> String

    /// The files waiting for the Drive permission; the alert asks for it.
    @State private var drivePrompt: [AttachmentRow]?
    /// The "Added to My Drive" popover: "header" or a tile's `driveKey`.
    @State private var popover: String?
    @State private var moving: DriveMoveTarget?

    private func key(_ attachment: AttachmentRow) -> String {
        MailStore.driveKey(attachment, message: message)
    }

    private var allSaved: Bool {
        attachments.allSatisfy { store.driveSaved[key($0)] != nil }
    }

    private var anySaving: Bool {
        attachments.contains { store.driveSaving.contains(key($0)) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(MessageAttachmentChipLayout.headerTitle(count: attachments.count))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("attachmentsHeader")
                Spacer(minLength: 0)
                addAllButton
                if attachments.count > 1 {
                    Button {
                        store.saveAllAttachments(attachments, message: message)
                    } label: {
                        Image(systemName: "arrow.down.to.line")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Download all")
                    .accessibilityLabel(
                        MessageAttachmentChipLayout.downloadAllLabel(count: attachments.count))
                    .accessibilityIdentifier("attachmentsDownloadAll")
                }
            }
            AttachmentTileGrid {
                ForEach(attachments, id: \.displayIdentity) { att in
                    let driveKey = key(att)
                    MessageAttachmentChip(
                        filename: att.filename,
                        sizeBytes: att.size,
                        iconName: iconName(att.mimeType),
                        drive: store.driveSaving.contains(driveKey) ? .saving
                            : store.driveSaved[driveKey] != nil ? .saved : .none,
                        drivePopover: popoverBinding(driveKey),
                        onQuickLook: { store.quickLookAttachment(att, message: message) },
                        onSave: { store.saveAttachment(att, message: message) },
                        onSaveAs: { store.saveAttachmentAs(att, message: message) },
                        onOpen: { store.openAttachment(att, message: message) },
                        onDrive: {
                            if let file = store.driveSaved[driveKey] {
                                moving = DriveMoveTarget(files: [file], accountId: message.accountId)
                            } else {
                                save([att], popoverOn: driveKey)
                            }
                        },
                        onOrganize: { organize([att]) })
                }
            }
        }
        .alert("Allow Google Drive access?",
               isPresented: Binding(get: { drivePrompt != nil }, set: { if !$0 { drivePrompt = nil } }),
               presenting: drivePrompt) { pending in
            Button("Continue in Browser") { grantThenSave(pending) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text(DriveAuthorization.explanation(accountId: message.accountId))
        }
        .sheet(item: $moving) { target in
            DriveMoveSheet(target: target)
        }
    }

    @ViewBuilder private var addAllButton: some View {
        if allSaved {
            Label("Added to Drive", systemImage: "checkmark")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("attachmentsAddedToDrive")
                .popover(isPresented: popoverBinding("header"), arrowEdge: .bottom) {
                    DriveAddedPopover(onOrganize: { organize(attachments) },
                                      onClose: { popover = nil })
                }
        } else {
            Button {
                save(attachments, popoverOn: "header")
            } label: {
                Label("Add to Drive", systemImage: "externaldrive.badge.plus")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(anySaving)
            .help(attachments.count == 1 ? "Add to Drive" : "Add all to Drive")
            .accessibilityIdentifier("attachmentsAddToDrive")
        }
    }

    private func popoverBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { popover == id }, set: { if !$0, popover == id { popover = nil } })
    }

    private func save(_ files: [AttachmentRow], popoverOn anchor: String) {
        guard store.hasDrivePermission(accountId: message.accountId) else {
            drivePrompt = files
            return
        }
        Task { @MainActor in
            do {
                let saved = try await store.addToDrive(files, message: message)
                if !saved.isEmpty { popover = anchor }
            } catch DriveError.notGranted {
                drivePrompt = files
            } catch {
                store.lastError = MailStore.driveMessage(for: error)
            }
        }
    }

    /// The browser consent, then the save it was asked for.
    private func grantThenSave(_ files: [AttachmentRow]) {
        Task { @MainActor in
            do {
                try await store.allowDrive(accountId: message.accountId)
                save(files, popoverOn: files.count == 1 && attachments.count > 1 ? key(files[0]) : "header")
            } catch {
                store.lastError = MailStore.driveMessage(for: error)
            }
        }
    }

    private func organize(_ files: [AttachmentRow]) {
        popover = nil
        let saved = files.compactMap { store.driveSaved[key($0)] }
        guard !saved.isEmpty else { return }
        moving = DriveMoveTarget(files: saved, accountId: message.accountId)
    }
}

/// "Added to My Drive   Organize   ×", under the button that saved.
struct DriveAddedPopover: View {
    let onOrganize: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text("Added to My Drive")
                .font(.system(size: 12.5))
                .accessibilityIdentifier("driveAddedPopover")
            Button("Organize", action: onOrganize)
                .buttonStyle(.link)
                .accessibilityIdentifier("driveOrganize")
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Close")
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

enum DriveTileState { case none, saving, saved }

struct MessageAttachmentChip: View {
    let filename: String
    let sizeBytes: Int
    let iconName: String
    let drive: DriveTileState
    let drivePopover: Binding<Bool>
    let onQuickLook: () -> Void
    let onSave: () -> Void
    let onSaveAs: () -> Void
    let onOpen: () -> Void
    let onDrive: () -> Void
    let onOrganize: () -> Void

    private enum Control: Hashable { case tile, preview, save, drive }
    @State private var hovering = false
    @FocusState private var focus: Control?

    /// Eye, download and Drive show on hover and on keyboard focus (Gmail),
    /// and while the Drive popover is up. Hidden by opacity, not removed,
    /// so Tab still reaches them.
    private var revealed: Bool { hovering || focus != nil || drivePopover.wrappedValue || drive == .saving }
    private static let exposesReveal = ProcessInfo.processInfo.environment["DREAMAIL_UI_TEST"] == "1"
    /// UI tests read whether the hover buttons show; no VoiceOver noise otherwise.
    private var revealValue: String { Self.exposesReveal ? (revealed ? "shown" : "hidden") : "" }

    // Typed values and the two helpers below keep `body` small: as one
    // expression it ran over the type checker's time limit (Xcode 27.3).
    private var driveTitle: String { drive == .saved ? "Organize in Drive" : "Add to Drive" }
    private var driveSymbol: String { drive == .saved ? "folder" : "externaldrive.badge.plus" }
    private var driveId: String { drive == .saved ? "attachmentDriveOrganize" : "attachmentAddToDrive" }

    var body: some View {
        let sizeText = ByteCountFormatter.string(fromByteCount: Int64(sizeBytes),
                                                 countStyle: .file)
        // One button over the whole tile, padding included.
        Button(action: onQuickLook) { tileLabel(sizeText) }
        .buttonStyle(.plain)
        .focused($focus, equals: .tile)
        .help(filename)
        .accessibilityLabel(MessageAttachmentChipLayout.tileAccessibilityLabel(
            filename: filename, sizeText: sizeText))
        .accessibilityHint("Opens the preview")
        .accessibilityIdentifier("attachmentTile")
        .accessibilityValue(revealValue)
        // The hover buttons below are hidden by opacity, so VoiceOver
        // reaches the same actions here.
        .accessibilityAction(named: "Quick Look", onQuickLook)
        .accessibilityAction(named: "Download", onSave)
        .accessibilityAction(named: driveTitle, onDrive)
        .overlay(alignment: .trailing) { hoverButtons }
        .background(Color.secondary.opacity(0.1),
                    in: RoundedRectangle(cornerRadius: MessageAttachmentChipLayout.cornerRadius))
        // Not `.onHover`: it did not fire for the owner on 0.13.0 (an HTML
        // mail opened from search) while clicks worked; the cause was not found.
        .background(PointerTrackingArea { hovering = $0 })
        .contextMenu {
            Button("Quick Look", action: onQuickLook)
            Button("Open", action: onOpen)
            Button("Download", action: onSave)
            Button("Save As…", action: onSaveAs)
            Button(driveTitle, action: onDrive)
        }
    }

    private func tileLabel(_ sizeText: String) -> some View {
        HStack(spacing: MessageAttachmentChipLayout.iconTextSpacing) {
            Image(systemName: iconName)
                .font(.system(size: 22))
                .foregroundStyle(Color.stable(for: filename))
            VStack(alignment: .leading, spacing: 1) {
                Text(filename)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    // Cut at the end, as Gmail does; the full name is the tooltip.
                    .truncationMode(.tail)
                Text(sizeText)
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, MessageAttachmentChipLayout.horizontalPadding)
        .padding(.vertical, MessageAttachmentChipLayout.verticalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var hoverButtons: some View {
        HStack(spacing: 0) {
            hoverButton("eye", help: "Preview", label: "Preview \(filename)",
                        id: "attachmentPreview", control: .preview, action: onQuickLook)
            hoverButton("arrow.down.circle", help: "Download",
                        label: "Download \(filename)",
                        id: "attachmentDownload", control: .save, action: onSave)
            if drive == .saving {
                ProgressView().controlSize(.small).frame(width: 30, height: 30)
                    .accessibilityLabel("Adding \(filename) to Drive")
            } else {
                hoverButton(driveSymbol, help: driveTitle, label: "\(driveTitle) \(filename)",
                            id: driveId, control: .drive, action: onDrive)
                    .popover(isPresented: drivePopover, arrowEdge: .bottom) {
                        DriveAddedPopover(onOrganize: onOrganize,
                                          onClose: { drivePopover.wrappedValue = false })
                    }
            }
        }
        .padding(.horizontal, 2)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .padding(.trailing, 4)
        .opacity(revealed ? 1 : 0)
    }

    private func hoverButton(_ symbol: String, help: String, label: String, id: String,
                             control: Control, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focus, equals: control)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// Reports the pointer entering and leaving the view it backs. An AppKit
/// tracking area in the view's visible rect, which AppKit recomputes at each
/// event, so it follows a tile moved by scrolling or by the body above it
/// resizing. Clicks pass through to the views above.
private struct PointerTrackingArea: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.onChange = onChange
    }

    final class TrackingView: NSView {
        var onChange: ((Bool) -> Void)?
        private var tracking: NSTrackingArea?
        private var inside = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            replaceArea()
            // A tile scrolled away from a still pointer gets no exit: hide.
            // Never show from here: the area may not count the pointer, and
            // the buttons stayed up after it left (CI); a tile scrolled under
            // a still pointer shows them at the first move. Async: this can
            // run inside SwiftUI's layout, where a state write is not allowed.
            DispatchQueue.main.async { [weak self] in
                guard let self, !pointerInside else { return }
                report(false)
            }
        }

        /// Shown only while AppKit's area counts the pointer inside, so its exit
        /// always comes: a new area, or one that sent a move or a late entry
        /// while counting it outside, would send none.
        private func replaceArea() {
            if let tracking { removeTrackingArea(tracking) }
            var options: NSTrackingArea.Options = [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect]
            if inside { options.insert(.assumeInside) }
            let area = NSTrackingArea(rect: .zero, options: options, owner: self, userInfo: nil)
            addTrackingArea(area)
            tracking = area
        }

        private var pointerInside: Bool {
            guard let window else { return false }
            return visibleRect.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
        }

        // Not forwarded: these are this area's own events, and SwiftUI gets its own.
        override func mouseEntered(with event: NSEvent) { report(true) }
        // A tile that arrived under a resting pointer: the first move inside.
        override func mouseMoved(with event: NSEvent) { report(true) }
        override func mouseExited(with event: NSEvent) { report(false) }

        private func report(_ value: Bool) {
            guard value != inside else { return }
            inside = value
            onChange?(value)
            // No loop: an area added with .assumeInside sends no entry.
            if value { replaceArea() }
        }
    }
}
