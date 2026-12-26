import SwiftUI
import AppKit

/// Shared handle so the format toolbar can mutate the live NSTextView
/// (and its selection) without the button stealing first-responder.
final class ComposeBodyFormatTarget {
    var apply: ((ComposeBodyEditor.FormatAction) -> Void)?
    func run(_ action: ComposeBodyEditor.FormatAction) { apply?(action) }
    /// Rewrites the body as one undoable edit (only the changed span is
    /// replaced) and parks the caret. False when no editor is mounted yet.
    var replaceText: ((String, Int) -> Bool)?
    /// Forgets the editor's undo history: after text was removed that ⌘Z
    /// must not bring back (decrypted text, before a save to Gmail).
    var forgetUndo: (() -> Void)?
    /// Compose "⋮" → Spell check: the macOS checker over the body.
    var checkSpelling: (() -> Void)?
    /// Puts images (with a `contentId`) in the body at the caret, as one
    /// undoable edit (DEC-276).
    var insertImages: (([MIMEBuilder.Attachment]) -> Void)?
}

/// Markdown-aware compose body editor.
///
/// Replaces SwiftUI `TextEditor` so we can:
/// 1. Live-highlight markdown markers (headers, bold, italic, code, math…)
/// 2. Handle formatting shortcuts (⌘B / ⌘I / …) before the field editor eats them
/// 3. Keep the binding as plain `String` (markdown source) for drafts/send
///
/// Slash-snippet ↑/↓/Return still work via ComposeView's local key monitor;
/// those keys only fire when the picker is open and we don't claim them here.
struct ComposeBodyEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    /// UTF-16 caret location (NSTextView selectedRange.location). Used by
    /// compose's `/` snippet trigger so the token ends at the caret, not the
    /// end of the body — multi-snippet and mid-message `/` depend on this.
    @Binding var caretUTF16: Int
    /// UTF-16 body selection, published only for user-driven selection changes.
    @Binding var selection: NSRange
    /// Gmail-style grey suffix drawn after the caret (greeting autocomplete).
    /// Not part of the model string — Tab in ComposeView commits it.
    var ghostText: String = ""
    /// Writing suggestions (Settings → AI): nil in editors that never offer
    /// them (the signature editor).
    var inlineSuggestions: InlineSuggestionSource? = nil
    var formatTarget: ComposeBodyFormatTarget?
    var fontSize: CGFloat = 14
    /// Files dropped on the body (Finder / other apps) — attach, don't insert
    /// paths into the markdown source.
    var onFilesDropped: (([URL]) -> Void)? = nil
    /// Height of the laid-out text (no padding), reported when it changes.
    /// Compose sizes the editor from this instead of estimating from the
    /// character count.
    var onTextHeightChange: ((CGFloat) -> Void)? = nil
    /// A paste whose pasteboard holds HTML or RTF is offered here first;
    /// true means it was handled (read it with `ComposeBodyTextView.richPayload`).
    /// Settings' signature editor only: compose leaves it nil and pastes
    /// plain text.
    var onRichPaste: ((NSPasteboard) -> Bool)? = nil
    /// Files or an image pasted (Finder copy, screenshot): compose puts an
    /// image in the body and attaches other files. Nil in the signature
    /// editor, where a paste is text only.
    var onPastedAttachment: ((ComposeAttachmentDrop.PastedAttachment) -> Void)? = nil
    /// The body's images in order, one per U+FFFC of `text` (DEC-276).
    /// Nil in the signature editor, which has none.
    var inlineImages: Binding<[MIMEBuilder.Attachment]>? = nil
    /// System spelling / grammar checks (Settings ▸ General ▸ Spelling).
    @AppStorage(ComposeSpellCheck.spellingKey) private var spellCheck = true
    @AppStorage(ComposeSpellCheck.grammarKey) private var grammarCheck = true
    @AppStorage(ComposeSpellLanguages.storageKey) private var spellLanguages = ""

    private var spellOptions: ComposeSpellCheck.Options {
        .init(spelling: spellCheck, grammar: grammarCheck, languages: spellLanguages)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, isFocused: $isFocused, caretUTF16: $caretUTF16,
                    selection: $selection,
                    formatTarget: formatTarget, onFilesDropped: onFilesDropped)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = ComposeBodyTextView()
        textView.delegate = context.coordinator
        context.coordinator.textView = textView
        textView.isRichText = false
        textView.allowsUndo = true
        // On the text view itself: SwiftUI's modifiers land on the scroll
        // view, so VoiceOver read the body as an unnamed text area (Gmail:
        // "Message Body").
        textView.setAccessibilityLabel("Message body")
        textView.font = .systemFont(ofSize: fontSize)
        textView.textColor = .labelColor
        // Natural writing direction so Hebrew/Arabic paragraphs base RTL
        // while English stays LTR (per first strong character / keyboard).
        textView.baseWritingDirection = .natural
        textView.typingAttributes = [
            .font: NSFont.systemFont(ofSize: fontSize),
            .foregroundColor: NSColor.labelColor,
        ]
        // Keep markdown source literal — curly quotes break `**` / `$`.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        ComposeSpellCheck.apply(spellOptions, to: textView)
        context.coordinator.appliedSpellOptions = spellOptions
        // Opaque fill matching the compose card so partial glyph updates after
        // delete never leave trails (drawsBackground=false + custom ghost draw
        // used to retain deleted characters under the caret).
        textView.backgroundColor = .windowBackgroundColor
        textView.drawsBackground = true
        textView.textContainerInset = NSSize(width: 0, height: 0)
        // Match TextEditor's ~5pt line fragment padding cancel used in ComposeView.
        textView.textContainer?.lineFragmentPadding = 0
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.textContainer?.widthTracksTextView = true
        // minSize defaults to the initial frame; leave it at zero so the
        // first layout pass (often 0×0 from SwiftUI) can't pin a stale width.
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                  height: CGFloat.greatestFiniteMagnitude)
        // Initial population is also programmatic: setting the string can
        // synchronously emit text/selection callbacks before the view mounts.
        context.coordinator.isProgrammaticUpdate = true
        textView.string = text
        context.coordinator.isProgrammaticUpdate = false
        context.coordinator.inlineImages = inlineImages
        context.coordinator.showImages(inlineImages?.wrappedValue ?? [])
        textView.pastedImages = { [weak coord = context.coordinator] text, ids in
            ComposeInlineImages.pasted(text, ids: ids, known: coord?.knownImages ?? [:])
        }
        textView.onFormat = { [weak coord = context.coordinator] action in
            coord?.apply(action)
        }
        textView.onFocusChange = { [weak coord = context.coordinator] focused in
            coord?.isFocused.wrappedValue = focused
        }
        textView.onFilesDropped = { [weak coord = context.coordinator] urls in
            coord?.onFilesDropped?(urls)
        }
        textView.onRichPaste = onRichPaste
        textView.onPastedAttachment = onPastedAttachment
        // Do NOT call registerForDraggedTypes here — NSView replaces (not
        // merges) the type set, which would wipe NSTextView's built-in
        // string/RTF/image registrations and break text drags into the body.
        // NSTextView already accepts .fileURL; performDragOperation intercepts.
        textView.ghostText = ghostText
        context.coordinator.suggestionSource = inlineSuggestions
        textView.onAcceptSuggestion = { [weak coord = context.coordinator] in
            coord?.acceptSuggestion() ?? false
        }
        textView.onDismissSuggestion = { [weak coord = context.coordinator] escaped in
            if escaped { coord?.suggestions?.dismiss() } else { coord?.suggestions?.cancel() }
        }
        context.coordinator.bindFormatTarget()
        Coordinator.highlight(textView, fontSize: fontSize)

        // OverlayComposeScrollView pins scrollerStyle so AppKit can't flip
        // back to legacy when a mouse is plugged in / "Always show scroll bars"
        // is on (that flip used to reflow the body on the next Enter).
        let scroll = OverlayComposeScrollView()
        // Match the text view so the gutter never shows a different clear/erase
        // path than the body (stale pixels on delete lived in that mismatch).
        scroll.drawsBackground = true
        scroll.backgroundColor = .windowBackgroundColor
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.horizontalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets()
        scroll.borderType = .noBorder
        scroll.documentView = textView
        context.coordinator.fontSize = fontSize
        context.coordinator.onTextHeightChange = onTextHeightChange
        context.coordinator.observeTextHeight(of: textView)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.fontSize = fontSize
        context.coordinator.onTextHeightChange = onTextHeightChange
        context.coordinator.formatTarget = formatTarget
        context.coordinator.onFilesDropped = onFilesDropped
        context.coordinator.bindFormatTarget()
        guard let textView = scroll.documentView as? ComposeBodyTextView else { return }
        context.coordinator.textView = textView
        textView.onFilesDropped = { [weak coord = context.coordinator] urls in
            coord?.onFilesDropped?(urls)
        }
        textView.onRichPaste = onRichPaste
        textView.onPastedAttachment = onPastedAttachment
        // Only on a Settings change: re-applying every update would undo a
        // per-view Edit ▸ Spelling and Grammar toggle on the next keystroke.
        if context.coordinator.appliedSpellOptions != spellOptions {
            ComposeSpellCheck.apply(spellOptions, to: textView)
            context.coordinator.appliedSpellOptions = spellOptions
        }

        if textView.string != text {
            // Suppress publishCaret while rewriting: assigning string and
            // setSelectedRange both fire textViewDidChangeSelection
            // synchronously, and writing the binding mid-updateNSView is
            // "modifying state during view update". Callers that rewrite
            // body_ also set caretUTF16 to the intended park position.
            let coord = context.coordinator
            coord.isProgrammaticUpdate = true
            // Invalidate any prior ghost before the string rewrite so old
            // overlay pixels can't sit on top of the new layout.
            textView.invalidateGhostDisplay()
            textView.string = text
            let maxLen = (text as NSString).length
            let loc = min(max(caretUTF16, 0), maxLen)
            textView.setSelectedRange(NSRange(location: loc, length: 0))
            // Keep the guard up through highlight so a future attribute/text
            // mutation inside it can't leak a binding write mid-update.
            Coordinator.highlight(textView, fontSize: fontSize)
            coord.isProgrammaticUpdate = false
        }
        // After a rewrite, or images that came from compose (an undone
        // send, a draft's files loaded): each U+FFFC shows its image.
        context.coordinator.inlineImages = inlineImages
        context.coordinator.showImages(inlineImages?.wrappedValue ?? [])
        // Covers programmatic text (a snippet, a prefill) and a font-size
        // change; cheap and silent when the height did not move.
        context.coordinator.reportTextHeight()

        if textView.ghostText != ghostText {
            textView.ghostText = ghostText
            // Typing along a suggestion can complete a greeting, which wins.
            if !ghostText.isEmpty { context.coordinator.suggestions?.cancel() }
        }
        context.coordinator.suggestionSource = inlineSuggestions
        // Encrypt turned on, the setting turned off, the `/` picker opened.
        if inlineSuggestions?.isAvailable() != true {
            context.coordinator.suggestions?.cancel(clearingCache: true)
        }

        // Only programmatically *take* focus (e.g. focusBody after prefill).
        // Never resign here: isFocused tracks first-responder, and blur-on-
        // false races click→toolbar→apply and steals caret from Subject/To.
        if isFocused, textView.window?.firstResponder !== textView {
            DispatchQueue.main.async {
                guard isFocused, textView.window?.firstResponder !== textView else { return }
                textView.window?.makeFirstResponder(textView)
            }
        }
    }

    enum FormatAction {
        case bold, italic, strikethrough, code, math, link
        case heading1, heading2, heading3
        case quote, bullet
        case underline, numbered, indentMore, indentLess, removeFormatting
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        var isFocused: Binding<Bool>
        var caretUTF16: Binding<Int>
        var selection: Binding<NSRange>
        var formatTarget: ComposeBodyFormatTarget?
        var onFilesDropped: (([URL]) -> Void)?
        weak var textView: ComposeBodyTextView?
        var fontSize: CGFloat = 14
        var onTextHeightChange: ((CGFloat) -> Void)?
        var appliedSpellOptions: ComposeSpellCheck.Options?
        var suggestionSource: InlineSuggestionSource?
        var inlineImages: Binding<[MIMEBuilder.Attachment]>?
        /// Every image this body held, by Content-ID: a paste of a copy
        /// brings one back.
        private(set) var knownImages: [String: ComposeInlineImageAttachment] = [:]
        /// The Content-IDs last written to `inlineImages`, in body order.
        private var publishedImageIds: [String?] = []
        /// The U+FFFC characters in the text when it was last read.
        private var publishedPlaceCount = 0
        /// Made on the first edit of an editor that offers suggestions.
        private(set) var suggestions: InlineSuggestionController?
        private var reportedTextHeight: CGFloat = -1
        private var frameObserver: NSObjectProtocol?

        deinit {
            if let frameObserver {
                NotificationCenter.default.removeObserver(frameObserver)
            }
        }

        /// A width change rewraps the text without any edit, so the frame is
        /// watched as well as `textDidChange`.
        func observeTextHeight(of textView: NSTextView) {
            textView.postsFrameChangedNotifications = true
            frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: textView, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reportTextHeight() }
            }
            reportTextHeight()
        }

        func reportTextHeight() {
            guard let textView,
                  let height = ComposeBodyLayout.textHeight(of: textView) else { return }
            guard abs(height - reportedTextHeight) > 0.5 else { return }
            reportedTextHeight = height
            // Never write SwiftUI state inside a layout or update pass.
            DispatchQueue.main.async { [weak self] in
                self?.onTextHeightChange?(height)
            }
        }
        /// True while updateNSView (or another external rewrite) is driving
        /// the text view — selection-change callbacks must not write the
        /// caret binding (SwiftUI forbids state mutation during view update).
        var isProgrammaticUpdate = false

        init(text: Binding<String>, isFocused: Binding<Bool>,
             caretUTF16: Binding<Int>,
             selection: Binding<NSRange>,
             formatTarget: ComposeBodyFormatTarget?,
             onFilesDropped: (([URL]) -> Void)?) {
            self.text = text
            self.isFocused = isFocused
            self.caretUTF16 = caretUTF16
            self.selection = selection
            self.formatTarget = formatTarget
            self.onFilesDropped = onFilesDropped
        }

        func bindFormatTarget() {
            formatTarget?.apply = { [weak self] action in
                self?.apply(action)
            }
            formatTarget?.replaceText = { [weak self] newText, caret in
                self?.replaceUndoably(with: newText, caretUTF16: caret) ?? false
            }
            formatTarget?.forgetUndo = { [weak self] in
                self?.textView?.undoManager?.removeAllActions()
            }
            formatTarget?.insertImages = { [weak self] files in
                self?.insertImages(files)
            }
            formatTarget?.checkSpelling = { [weak self] in
                guard let textView = self?.textView else { return }
                textView.window?.makeFirstResponder(textView)
                // Opens Spelling and Grammar on the first misspelled word.
                textView.showGuessPanel(nil)
                textView.checkSpelling(nil)
            }
        }

        /// A programmatic rewrite (a signature swap) through the text
        /// system: shouldChangeText + didChangeText register it as one undo
        /// step, so ⌘Z brings the text back and earlier undo records keep
        /// pointing into the same string. Focus is not taken.
        func replaceUndoably(with newText: String, caretUTF16: Int) -> Bool {
            guard let textView,
                  UndoableTextEdit.replace(in: textView, with: newText, actionName: "Signature")
            else { return false }
            let length = (newText as NSString).length
            textView.setSelectedRange(NSRange(location: min(max(caretUTF16, 0), length), length: 0))
            text.wrappedValue = newText
            Self.highlight(textView, fontSize: fontSize)
            return true
        }

        private func imageAttachment(for file: MIMEBuilder.Attachment) -> ComposeInlineImageAttachment? {
            guard let id = file.contentId else { return nil }
            if let image = knownImages[id] { return image }
            let image = ComposeInlineImageAttachment(file: file)
            knownImages[id] = image
            return image
        }

        /// `files` on the U+FFFC characters, in order, unless they show
        /// them already.
        func showImages(_ files: [MIMEBuilder.Attachment]) {
            guard let storage = textView?.textStorage else { return }
            // The text may have been set again: the next edit compares with it.
            publishedPlaceCount = ComposeInlineImages.placeholderIndexes(in: storage.string).count
            let ids = files.map(\.contentId)
            guard ids != ComposeInlineImages.images(in: storage).map(\.file.contentId) else { return }
            ComposeInlineImages.attach(files.compactMap(imageAttachment(for:)), in: storage)
            // Compose learns what the text really shows (an image without
            // a place goes, the order is the text's), outside the update.
            publishedImageIds = ids
            DispatchQueue.main.async { [weak self] in
                guard let self, let textView = self.textView else { return }
                self.publishImages(textView)
            }
        }

        /// Images pasted or dropped: in at the caret, one undo step.
        func insertImages(_ files: [MIMEBuilder.Attachment]) {
            guard let textView, let storage = textView.textStorage else { return }
            let inserted = NSMutableAttributedString()
            for image in files.compactMap(imageAttachment(for:)) {
                inserted.append(NSAttributedString(attachment: image))
            }
            guard inserted.length > 0 else { return }
            textView.window?.makeFirstResponder(textView)
            let range = textView.rangeForUserTextChange
            guard range.location != NSNotFound,
                  textView.shouldChangeText(in: range, replacementString: inserted.string) else { return }
            storage.replaceCharacters(in: range, with: inserted)
            textView.didChangeText()
            textView.setSelectedRange(NSRange(location: range.location + inserted.length, length: 0))
            textView.undoManager?.setActionName("Paste")
        }

        /// After an edit: U+FFFC left without its image gets it back, and
        /// compose learns the images now in the body.
        private func publishImages(_ textView: NSTextView) {
            guard let storage = textView.textStorage, inlineImages != nil else { return }
            // Only images the body showed before this edit, in body order.
            let before = publishedImageIds.compactMap { $0.flatMap { knownImages[$0] } }
            publishedPlaceCount = ComposeInlineImages.reattachMissing(
                before, placesBefore: publishedPlaceCount, in: storage)
            let current = ComposeInlineImages.images(in: storage)
            let ids = current.map(\.file.contentId)
            guard ids != publishedImageIds else { return }
            publishedImageIds = ids
            inlineImages?.wrappedValue = current.map(\.file)
        }

        private func publishCaret(_ textView: NSTextView) {
            guard !isProgrammaticUpdate else { return }
            let loc = textView.selectedRange().location
            if caretUTF16.wrappedValue != loc {
                caretUTF16.wrappedValue = loc
            }
        }

        private func publishSelection(_ textView: NSTextView) {
            // Selection callbacks fire synchronously during updateNSView's
            // string/setSelectedRange rewrite; never publish state mid-update.
            guard !isProgrammaticUpdate else { return }
            let range = textView.selectedRange()
            if selection.wrappedValue != range {
                selection.wrappedValue = range
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            // textDidChange also fires for some programmatic edits; skip the
            // binding write when we're mid-rewrite so SwiftUI doesn't see a
            // state mutation inside updateNSView.
            if !isProgrammaticUpdate {
                text.wrappedValue = textView.string
                publishImages(textView)
            }
            publishCaret(textView)
            publishSelection(textView)
            Self.highlight(textView, fontSize: fontSize)
            reportTextHeight()
            // Ghost is drawn outside the text system — force a full body
            // redraw after every edit so deleted glyphs + old ghost suffix
            // never leave a double-image under the caret.
            if let body = textView as? ComposeBodyTextView {
                body.invalidateGhostDisplay()
                body.needsDisplay = true
                suggestInput(body)
            }
        }

        /// Restarts the suggestion pause on an edit or caret move, unless the
        /// edit types the suggestion itself; a programmatic rewrite (a
        /// prefill, an AI draft) only hides it.
        private func suggestInput(_ textView: ComposeBodyTextView) {
            // No work per keystroke with the setting off, and no cached ghost
            // once Encrypt is on.
            guard suggestionSource?.isAvailable() == true else {
                suggestions?.cancel(clearingCache: true)
                return
            }
            if suggestions == nil {
                let controller = InlineSuggestionController(fetch: InlineSuggestions.liveFetch)
                controller.onSuggestion = { [weak textView] text in
                    guard let textView else { return }
                    // Read out once, not again for each letter typed along it.
                    let isNew = textView.suggestionText.isEmpty
                    textView.suggestionText = text
                    guard isNew, !text.isEmpty else { return }
                    NSAccessibility.post(element: textView, notification: .announcementRequested,
                                         userInfo: [
                                            .announcement: "Suggestion: \(text). Tab to accept",
                                            .priority: NSAccessibilityPriorityLevel.low.rawValue,
                                         ])
                }
                suggestions = controller
            }
            // An input method composing text (marked text) owns the caret.
            guard !isProgrammaticUpdate, !textView.hasMarkedText(),
                  textView.selectedRange().length == 0 else {
                suggestions?.cancel()
                return
            }
            suggestions?.inputChanged(
                text: textView.string, caretUTF16: textView.selectedRange().location
            ) { [weak self, weak textView] prefix in
                // Read again after the pause: greeting completion wins, and
                // the body must still have focus.
                guard let self, let textView, let source = self.suggestionSource,
                      source.isAvailable(), textView.ghostText.isEmpty, !textView.hasMarkedText(),
                      textView.window?.firstResponder === textView else { return nil }
                let context = await source.context()
                // Encrypt may have come on while the earlier messages were read.
                guard self.suggestionSource?.isAvailable() == true else { return nil }
                return LLMPrompts.inlineSuggestion(prefix: prefix, context: context)
            }
        }

        /// Tab or → with a suggestion showing: insert it as typed text (one
        /// undo step, and the next suggestion pause starts from there).
        func acceptSuggestion() -> Bool {
            guard let textView, textView.ghostText.isEmpty,
                  let text = suggestions?.accept().map(ComposeInlineImages.withoutPlaces) else { return false }
            // Its own undo step: ⌘Z takes back the suggestion, not the typing.
            textView.breakUndoCoalescing()
            textView.insertText(text, replacementRange: textView.selectedRange())
            textView.breakUndoCoalescing()
            return true
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? ComposeBodyTextView,
                  textView === self.textView else { return }
            publishCaret(textView)
            publishSelection(textView)
            // Selection moves the ghost anchor (or hides it when length > 0).
            // Property `ghostText` may be unchanged, so didSet won't redraw.
            textView.invalidateGhostDisplay()
            suggestInput(textView)
        }

        func apply(_ action: FormatAction) {
            guard let textView else { return }
            // Toolbar buttons can steal first responder — reclaim it so the
            // caret stays visible and further typing lands in the body.
            textView.window?.makeFirstResponder(textView)
            let sel = textView.selectedRange()
            let source = textView.string
            let result: (text: String, selection: NSRange)
            switch action {
            case .bold:          result = Markdown.toggleWrap(source, selection: sel, open: "**", close: "**")
            case .italic:        result = Markdown.toggleWrap(source, selection: sel, open: "*", close: "*")
            case .strikethrough: result = Markdown.toggleWrap(source, selection: sel, open: "~~", close: "~~")
            case .code:          result = Markdown.toggleWrap(source, selection: sel, open: "`", close: "`")
            case .math:          result = Markdown.toggleWrap(source, selection: sel, open: "$", close: "$")
            case .link:
                // Selected text becomes the label; URL placeholder selected for overwrite.
                let ns = source as NSString
                let label = sel.length > 0 ? ns.substring(with: sel) : "text"
                let insert = "[\(label)](url)"
                let replaced = ns.replacingCharacters(in: sel, with: insert)
                let urlStart = sel.location + 1 + (label as NSString).length + 2  // after "]("
                result = (replaced, NSRange(location: urlStart, length: 3))
            case .heading1: result = Markdown.toggleLinePrefix(source, selection: sel, prefix: "# ")
            case .heading2: result = Markdown.toggleLinePrefix(source, selection: sel, prefix: "## ")
            case .heading3: result = Markdown.toggleLinePrefix(source, selection: sel, prefix: "### ")
            case .quote:    result = Markdown.toggleLinePrefix(source, selection: sel, prefix: "> ")
            case .bullet:   result = Markdown.toggleLinePrefix(source, selection: sel, prefix: "- ")
            case .underline: result = Markdown.toggleUnderline(source, selection: sel)
            case .numbered: result = Markdown.toggleNumberedList(source, selection: sel)
            case .indentMore:
                result = Markdown.indentLines(source, selection: sel, outdent: false)
            case .indentLess:
                result = Markdown.indentLines(source, selection: sel, outdent: true)
            case .removeFormatting: result = Markdown.removeInlineFormatting(source, selection: sel)
            }
            guard result.text != source || result.selection != sel else { return }
            // Replace only the changed span so undo is a small step.
            if let storage = textView.textStorage,
               let (range, replacement) = Self.changedSpan(from: source, to: result.text) {
                guard textView.shouldChangeText(in: range, replacementString: replacement)
                else { return }
                storage.beginEditing()
                storage.replaceCharacters(in: range, with: replacement)
                storage.endEditing()
                textView.didChangeText()
            } else if let storage = textView.textStorage {
                let full = NSRange(location: 0, length: storage.length)
                guard textView.shouldChangeText(in: full, replacementString: result.text)
                else { return }
                storage.beginEditing()
                storage.replaceCharacters(in: full, with: result.text)
                storage.endEditing()
                textView.didChangeText()
            } else {
                textView.string = result.text
            }
            textView.setSelectedRange(result.selection)
            text.wrappedValue = result.text
            Self.highlight(textView, fontSize: fontSize)
        }

        /// Common-prefix/suffix diff so a Bold toggle undoes as two characters,
        /// not a whole-document replacement.
        static func changedSpan(from old: String, to new: String)
            -> (range: NSRange, replacement: String)? {
            UndoableTextEdit.changedSpan(from: old, to: new)
        }

        // Cached once — highlight runs on every keystroke.
        private static let reFence = try! NSRegularExpression(pattern: #"(?m)^```.*$"#)
        private static let reHeading = try! NSRegularExpression(pattern: #"(?m)^(#{1,6})(\s+)(.+)$"#)
        private static let reDisplayMath = try! NSRegularExpression(pattern: #"\$\$[^$]+\$\$"#)
        private static let reInlineMath = try! NSRegularExpression(pattern: Markdown.inlineMathPattern)
        private static let reInlineCode = try! NSRegularExpression(pattern: #"`[^`\n]+`"#)
        // Emphasis uses the send path's own patterns (Markdown.swift), so the
        // editor never styles text that the sent HTML leaves literal.
        private static let reBoldStar = try! NSRegularExpression(pattern: Markdown.boldStarPattern)
        private static let reBoldUnder = try! NSRegularExpression(pattern: Markdown.boldUnderscorePattern)
        private static let reStrike = try! NSRegularExpression(pattern: #"~~[^~\n]+~~"#)
        private static let reUnderline = try! NSRegularExpression(pattern: Markdown.underlinePattern)
        private static let reItalicStar = try! NSRegularExpression(pattern: Markdown.italicStarPattern)
        private static let reItalicUnder = try! NSRegularExpression(pattern: Markdown.italicUnderscorePattern)
        private static let reLineMarker = try! NSRegularExpression(pattern: #"(?m)^(\s*)(>|\d+\.|[-*+])(\s)"#)
        private static let reDimBoldStar = reBoldStar
        private static let reDimBoldUnder = reBoldUnder
        private static let reDimStrike = try! NSRegularExpression(pattern: #"(~~)([^~\n]+)(~~)"#)
        private static let reDimUnderline = reUnderline
        private static let reDimItalicStar = reItalicStar
        private static let reDimItalicUnder = reItalicUnder
        private static let reDimCode = try! NSRegularExpression(pattern: #"(`)([^`\n]+)(`)"#)
        private static let reDimMath = try! NSRegularExpression(pattern: #"(?<![\$\w])(\$)((?:[^$\n]*[^\s$])?)(\$)(?![\d$])"#)

        static func highlight(_ textView: NSTextView, fontSize: CGFloat) {
            guard let storage = textView.textStorage else { return }
            let plain = NSFont.systemFont(ofSize: fontSize)
            let bold = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
            let mono = NSFont.monospacedSystemFont(ofSize: fontSize - 1, weight: .regular)
            let heading = NSFont.systemFont(ofSize: fontSize + 2, weight: .semibold)
            let marker = NSColor.tertiaryLabelColor
            let accent = MailAccent.current.nsColor(\.text)
            let codeBg = MailAccent.current.nsColor(\.foreground).withAlphaComponent(0.12)
            let mathColor = NSColor.systemPurple

            let full = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            // The body's images keep their attachment: setAttributes below
            // would drop it.
            var images: [(NSRange, Any)] = []
            storage.enumerateAttribute(.attachment, in: full) { value, range, _ in
                if let value { images.append((range, value)) }
            }
            // Base font/color only — paragraph BiDi + URL isolation are
            // re-applied below so setAttributes does not leave an LTR-only
            // surface after every keystroke.
            storage.setAttributes([
                .font: plain,
                .foregroundColor: NSColor.labelColor,
            ], range: full)
            for (range, value) in images { storage.addAttribute(.attachment, value: value, range: range) }

            let s = textView.string
            let ns = s as NSString

            applyBidiAttributes(to: storage, string: s, fullRange: full)

            func apply(_ re: NSRegularExpression, attrs: [NSAttributedString.Key: Any]) {
                re.enumerateMatches(in: s, options: [], range: full) { match, _, _ in
                    guard let match else { return }
                    storage.addAttributes(attrs, range: match.range)
                }
            }

            // Fenced code blocks (line-based).
            let fenceMatches = reFence.matches(in: s, range: full)
            var fi = 0
            while fi + 1 < fenceMatches.count {
                let a = fenceMatches[fi].range
                let b = fenceMatches[fi + 1].range
                let block = NSRange(location: a.location,
                                    length: NSMaxRange(b) - a.location)
                storage.addAttributes([
                    .font: mono,
                    .foregroundColor: NSColor.labelColor,
                    .backgroundColor: codeBg,
                ], range: block)
                storage.addAttributes([.foregroundColor: marker], range: a)
                storage.addAttributes([.foregroundColor: marker], range: b)
                fi += 2
            }

            // Headings: whole line slightly larger; # markers dimmed.
            reHeading.enumerateMatches(in: s, range: full) { match, _, _ in
                guard let match, match.numberOfRanges >= 4 else { return }
                storage.addAttributes([.font: heading, .foregroundColor: NSColor.labelColor],
                                      range: match.range)
                storage.addAttributes([.foregroundColor: marker, .font: plain],
                                      range: match.range(at: 1))
            }

            apply(reDisplayMath, attrs: [.font: mono, .foregroundColor: mathColor])
            apply(reInlineMath, attrs: [.font: mono, .foregroundColor: mathColor])
            apply(reInlineCode, attrs: [
                .font: mono, .foregroundColor: accent, .backgroundColor: codeBg,
            ])
            apply(reBoldStar, attrs: [.font: bold])
            apply(reBoldUnder, attrs: [.font: bold])
            apply(reStrike, attrs: [.strikethroughStyle: NSUnderlineStyle.single.rawValue])
            apply(reUnderline, attrs: [.underlineStyle: NSUnderlineStyle.single.rawValue])
            apply(reItalicStar, attrs: [.obliqueness: 0.15])
            apply(reItalicUnder, attrs: [.obliqueness: 0.15])
            // Present links as normal rich-text anchors. The backing string
            // deliberately remains `[label](url)` for draft/send compatibility,
            // but source-only brackets/destination glyphs collapse to nearly
            // zero width so compose shows only the human-readable label.
            let linkAttrs: [NSAttributedString.Key: Any] = [
                .foregroundColor: accent,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ]
            let concealedAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 0.01),
                .foregroundColor: NSColor.clear,
                .underlineStyle: 0,
            ]
            for presentation in ComposeLinks.editorPresentations(in: s) {
                storage.addAttributes(linkAttrs, range: presentation.visibleRange)
                for range in presentation.concealedRanges {
                    storage.addAttributes(concealedAttrs, range: range)
                }
            }

            reLineMarker.enumerateMatches(in: s, range: full) { match, _, _ in
                guard let match, match.numberOfRanges >= 3 else { return }
                storage.addAttributes([.foregroundColor: marker], range: match.range(at: 2))
            }

            dimMarkers(in: storage, string: ns, re: reDimBoldStar)
            dimMarkers(in: storage, string: ns, re: reDimBoldUnder)
            dimMarkers(in: storage, string: ns, re: reDimStrike)
            dimMarkers(in: storage, string: ns, re: reDimUnderline)
            dimMarkers(in: storage, string: ns, re: reDimItalicStar)
            dimMarkers(in: storage, string: ns, re: reDimItalicUnder)
            dimMarkers(in: storage, string: ns, re: reDimCode)
            dimMarkers(in: storage, string: ns, re: reDimMath)

            storage.endEditing()
        }

        private static func dimMarkers(in storage: NSTextStorage, string: NSString,
                                       re: NSRegularExpression) {
            let full = NSRange(location: 0, length: string.length)
            let marker = NSColor.tertiaryLabelColor
            re.enumerateMatches(in: string as String, range: full) { match, _, _ in
                guard let match, match.numberOfRanges >= 4 else { return }
                storage.addAttributes([.foregroundColor: marker], range: match.range(at: 1))
                storage.addAttributes([.foregroundColor: marker], range: match.range(at: 3))
            }
        }

        /// Per-paragraph base writing direction + LTR isolation on bare URLs.
        /// Does not mutate the plain `string` model — attributes only — so
        /// drafts/send stay free of FSI/PDI control characters.
        private static func applyBidiAttributes(to storage: NSTextStorage,
                                                string: String,
                                                fullRange: NSRange) {
            guard fullRange.length > 0 else { return }
            let ns = string as NSString

            // Paragraph base direction from first strong character.
            // Style range includes the paragraph terminator (`paraEnd`) so
            // AppKit fixAttributes sees a uniform style across the whole
            // paragraph; direction is still detected from content only.
            var paraStart = 0
            while paraStart <= ns.length {
                let rest = NSRange(location: paraStart, length: ns.length - paraStart)
                var paraEnd = NSMaxRange(rest)
                var contentsEnd = paraEnd
                if rest.length > 0 {
                    ns.getParagraphStart(nil, end: &paraEnd,
                                         contentsEnd: &contentsEnd,
                                         for: NSRange(location: paraStart, length: 0))
                }
                let styleLen = max(0, paraEnd - paraStart)
                if styleLen > 0 {
                    let styleRange = NSRange(location: paraStart, length: styleLen)
                    let contentLen = max(0, contentsEnd - paraStart)
                    let paraText = contentLen > 0
                        ? ns.substring(with: NSRange(location: paraStart, length: contentLen))
                        : ""
                    let style = NSMutableParagraphStyle()
                    style.alignment = .natural
                    switch TextDirection.base(of: paraText) {
                    case .rtl:
                        style.baseWritingDirection = .rightToLeft
                    case .ltr:
                        style.baseWritingDirection = .leftToRight
                    case .neutral:
                        style.baseWritingDirection = .natural
                    }
                    storage.addAttribute(.paragraphStyle, value: style, range: styleRange)
                }
                if paraEnd <= paraStart { break }
                paraStart = paraEnd
            }

            // Isolate bare URLs as LTR embeddings so Hebrew+URL lines do not
            // visually shred (Unicode Bidirectional Algorithm).
            // Embedding (not isolate) is the best AppKit attribute can do —
            // true FSI would require control chars in the model string.
            // writingDirection: NSWritingDirection | NSWritingDirectionFormatType
            let ltrEmbed = NSNumber(value:
                NSWritingDirection.leftToRight.rawValue
                | NSWritingDirectionFormatType.embedding.rawValue)
            for range in TextDirection.ltrIsolateNSRanges(in: string) {
                guard NSIntersectionRange(range, fullRange).length == range.length
                else { continue }
                storage.addAttribute(.writingDirection, value: [ltrEmbed], range: range)
            }
        }
    }
}

/// NSScrollView that never yields to legacy scrollers.
///
/// AppKit resets `scrollerStyle` when `NSScroller.preferredScrollerStyle`
/// changes (mouse connect, System Settings). Legacy style steals ~15pt of
/// clip width the moment the body overflows — the Enter-key reflow jump.
/// Forcing overlay here (not just in makeNSView) closes the one-frame window
/// where a style flip could still reflow before the next updateNSView.
final class OverlayComposeScrollView: NSScrollView {
    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        super.scrollerStyle = .overlay
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        super.scrollerStyle = .overlay
    }
}

/// NSTextView that claims markdown formatting key equivalents and reports
/// first-responder focus (not just the editing session).
final class ComposeBodyTextView: ComposeCaretSettlingTextView {
    var onFormat: ((ComposeBodyEditor.FormatAction) -> Void)?
    var onFocusChange: ((Bool) -> Void)?
    /// Finder / other-app file drops → compose attachments (not path text).
    var onFilesDropped: (([URL]) -> Void)?
    /// See `ComposeBodyEditor.onRichPaste`.
    var onRichPaste: ((NSPasteboard) -> Bool)?
    /// See `ComposeBodyEditor.onPastedAttachment`.
    var onPastedAttachment: ((ComposeAttachmentDrop.PastedAttachment) -> Void)?
    /// Pasted or dropped text holding U+FFFC, and the Content-IDs a copy
    /// from this body named (`imageIdsType`): the text with those images.
    var pastedImages: ((String, [String]) -> NSAttributedString)?
    /// Copy, cut and drag of text holding images name them here, so a
    /// paste in the same body brings them back (DEC-276).
    static let imageIdsType = NSPasteboard.PasteboardType("io.github.bateman.DreaMail.compose-image-ids")
    private static let plainTextTypes: Set<NSPasteboard.PasteboardType> = [
        .string, NSPasteboard.PasteboardType("NSStringPboardType"),
    ]
    /// Grey ghost suffix after the caret (greeting autocomplete). Drawn only;
    /// never part of `string` / the SwiftUI binding.
    var ghostText: String = "" {
        didSet {
            if oldValue != ghostText { invalidateGhostDisplay() }
        }
    }
    /// Grey writing suggestion after the caret. The greeting ghost wins.
    var suggestionText: String = "" {
        didSet {
            guard oldValue != suggestionText else { return }
            invalidateGhostDisplay()
            updateSuggestionMarker()
        }
    }
    var onAcceptSuggestion: (() -> Bool)?
    /// True for Esc.
    var onDismissSuggestion: ((Bool) -> Void)?
    /// What is drawn after the caret.
    var displayedGhost: String {
        InlineSuggestions.ghost(greeting: ghostText, suggestion: suggestionText)
    }
    /// The ghost is only drawn, so this clear label carries the suggestion
    /// to VoiceOver and UI tests.
    private var suggestionMarker: NSTextField?

    private func updateSuggestionMarker() {
        guard !suggestionText.isEmpty else {
            suggestionMarker?.removeFromSuperview()
            suggestionMarker = nil
            return
        }
        let marker = suggestionMarker ?? NSTextField(labelWithString: "")
        marker.stringValue = suggestionText
        marker.textColor = .clear
        marker.setAccessibilityLabel("Suggestion, press Tab to accept")
        marker.setAccessibilityIdentifier("compose.inlineSuggestion")
        marker.frame = NSRect(x: 0, y: 0, width: 1, height: 1)
        if marker.superview == nil { addSubview(marker) }
        suggestionMarker = marker
    }

    /// A text view does not list its subviews to accessibility on its own.
    override func accessibilityChildren() -> [Any]? {
        let children = super.accessibilityChildren() ?? []
        guard let suggestionMarker else { return children }
        return children + [suggestionMarker]
    }

    /// Gmail: Tab accepts; → accepts too (the ghost only shows at the end
    /// of a line). A key that types the suggestion's next character keeps
    /// the rest (DEC-299); any other key hides it.
    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        let accepts = plain && (event.keyCode == 48 || event.keyCode == 124)
        let typesAlong = event.modifierFlags.isDisjoint(with: [.command, .control])
            && InlineSuggestions.rest(of: suggestionText, after: event.characters ?? "") != nil
        if !suggestionText.isEmpty, !accepts, !typesAlong { onDismissSuggestion?(event.keyCode == 53) }
        super.keyDown(with: event)
        // The key started an input method's composition instead of typing.
        if !suggestionText.isEmpty, hasMarkedText() { onDismissSuggestion?(false) }
    }

    override func insertTab(_ sender: Any?) {
        if !suggestionText.isEmpty, onAcceptSuggestion?() == true { return }
        super.insertTab(sender)
    }

    /// Gmail: ⇧Tab leaves the body for the field before it (Subject). A
    /// plain text view does nothing on ⇧Tab, so the keyboard was stuck here.
    override func insertBacktab(_ sender: Any?) {
        window?.selectPreviousKeyView(self)
    }

    override func moveRight(_ sender: Any?) {
        if !suggestionText.isEmpty, onAcceptSuggestion?() == true { return }
        super.moveRight(sender)
    }

    /// Last rect where ghost text was painted — invalidated on move/clear so
    /// partial dirty-rects after delete can't leave a double image.
    private var lastGhostRect: NSRect = .null

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocusChange?(true) }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            onFocusChange?(false)
            onDismissSuggestion?(false)
        }
        return ok
    }

    /// Mark the previous ghost overlay dirty.
    ///
    /// Always full-view redraw: the overlay is drawn outside the text system,
    /// so partial dirty rects alone aren't enough after delete/selection moves.
    /// `lastGhostRect` is still tracked for future tighter invalidation.
    func invalidateGhostDisplay() {
        if !lastGhostRect.isNull {
            setNeedsDisplay(lastGhostRect.insetBy(dx: -4, dy: -4))
        }
        lastGhostRect = .null
        needsDisplay = true
    }

    override func setSelectedRanges(_ ranges: [NSValue],
                                    affinity: NSSelectionAffinity,
                                    stillSelecting: Bool) {
        invalidateGhostDisplay()
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
        // New caret/selection may need ghost at a different anchor.
        if !displayedGhost.isEmpty { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawGhostText()
    }

    /// Gmail-style tertiary label ghost after a zero-length caret.
    private func drawGhostText() {
        guard !displayedGhost.isEmpty else {
            lastGhostRect = .null
            return
        }
        let sel = selectedRange()
        guard sel.length == 0 else {
            lastGhostRect = .null
            return
        }
        guard let lm = layoutManager, let tc = textContainer,
              // An Objective-C exception here must not unwind through
              // SwiftUI (see SafeTextLayout.h).
              MMEnsureTextLayout(lm, tc) else { return }
        let font = self.font ?? NSFont.systemFont(ofSize: 14)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.tertiaryLabelColor,
        ]
        let origin = textContainerOrigin
        let charIndex = min(sel.location, (string as NSString).length)
        let drawPoint: NSPoint
        if (string as NSString).length == 0 {
            // Empty body: prefer the layout manager's extra line fragment
            // (real caret metrics) over a hand-rolled origin pin.
            let extra = lm.extraLineFragmentUsedRect
            if extra.height > 0 {
                drawPoint = NSPoint(x: origin.x + extra.minX, y: origin.y + extra.minY)
            } else {
                drawPoint = NSPoint(
                    x: origin.x + tc.lineFragmentPadding,
                    y: origin.y)
            }
        } else {
            // Prefer caret rect from firstRect — handles trailing spaces and
            // end-of-document without zero-width boundingRect glitches.
            let caretRange = NSRange(location: charIndex, length: 0)
            let caretRect = firstRect(forCharacterRange: caretRange, actualRange: nil)
            if caretRect.height > 0, let win = window {
                // firstRect is in screen coords; convert into this view.
                let inWindow = win.convertFromScreen(caretRect)
                let inView = convert(inWindow, from: nil)
                drawPoint = NSPoint(x: inView.minX, y: inView.minY)
            } else {
                let length = (string as NSString).length
                if charIndex >= length {
                    var used = lm.usedRect(for: tc)
                    if lm.extraLineFragmentUsedRect.height > 0 {
                        used = lm.extraLineFragmentUsedRect
                        drawPoint = NSPoint(x: origin.x + used.minX,
                                            y: origin.y + used.minY)
                    } else {
                        let lastChar = max(0, length - 1)
                        let g = lm.glyphIndexForCharacter(at: lastChar)
                        var lineRange = NSRange()
                        let line = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: &lineRange)
                        let loc = lm.location(forGlyphAt: g)
                        let glyphW = lm.boundingRect(
                            forGlyphRange: NSRange(location: g, length: 1),
                            in: tc).width
                        drawPoint = NSPoint(x: origin.x + loc.x + glyphW,
                                            y: origin.y + line.minY)
                    }
                } else {
                    let g = lm.glyphIndexForCharacter(at: charIndex)
                    var lineRange = NSRange()
                    let line = lm.lineFragmentRect(forGlyphAt: g, effectiveRange: &lineRange)
                    let loc = lm.location(forGlyphAt: g)
                    drawPoint = NSPoint(x: origin.x + loc.x, y: origin.y + line.minY)
                }
            }
        }
        // Flipped view: draw(at:) treats y as the top of the string's box when
        // using NSStringDrawing with default (we center within line height).
        let size = (displayedGhost as NSString).size(withAttributes: attrs)
        let lineH = lm.extraLineFragmentRect.height > 0
            ? lm.extraLineFragmentRect.height
            : font.boundingRectForFont.height
        let y = drawPoint.y + max(0, (lineH - size.height) / 2)
        let originDraw = NSPoint(x: drawPoint.x, y: y)
        lastGhostRect = NSRect(origin: originDraw, size: size)
        (displayedGhost as NSString).draw(at: originDraw, withAttributes: attrs)
    }

    // MARK: - File drag → attachments

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if ComposeAttachmentDrop.containsFileURLs(sender.draggingPasteboard) {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if ComposeAttachmentDrop.containsFileURLs(sender.draggingPasteboard) {
            return .copy
        }
        return super.draggingUpdated(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if ComposeAttachmentDrop.containsFileURLs(sender.draggingPasteboard) {
            return true
        }
        return super.prepareForDragOperation(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = ComposeAttachmentDrop.fileURLs(from: sender.draggingPasteboard)
        guard !urls.isEmpty else {
            return super.performDragOperation(sender)
        }
        // Never insert file paths into the markdown body. An image goes in
        // where it was dropped (Gmail), through compose: the caret moves there.
        if urls.contains(where: ComposeInlineImages.isInlineImageFile) {
            let index = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
            if index != NSNotFound { setSelectedRange(NSRange(location: index, length: 0)) }
        }
        onFilesDropped?(urls)
        return true
    }

    override func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard super.writeSelection(to: pboard, types: types) else { return false }
        guard let storage = textStorage, NSMaxRange(selectedRange()) <= storage.length else { return true }
        let ids = ComposeInlineImages.images(in: storage.attributedSubstring(from: selectedRange()))
            .compactMap(\.file.contentId)
        if !ids.isEmpty {
            pboard.addTypes([Self.imageIdsType], owner: nil)
            pboard.setPropertyList(ids, forType: Self.imageIdsType)
        }
        return true
    }

    /// Text with U+FFFC from a paste or a drop: a copy from this body gets
    /// its images back; any other U+FFFC is dropped, never left bare.
    override func readSelection(from pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard Self.plainTextTypes.contains(type), let text = pboard.string(forType: .string),
              text.contains(ComposeInlineImages.placeholder) else {
            return super.readSelection(from: pboard, type: type)
        }
        let ids = pboard.propertyList(forType: Self.imageIdsType) as? [String] ?? []
        let pasted = pastedImages?(text, ids)
            ?? NSAttributedString(string: text.replacingOccurrences(of: ComposeInlineImages.placeholder, with: ""))
        let range = rangeForUserTextChange
        guard range.location != NSNotFound, let storage = textStorage,
              shouldChangeText(in: range, replacementString: pasted.string) else { return false }
        storage.replaceCharacters(in: range, with: pasted)
        didChangeText()
        setSelectedRange(NSRange(location: range.location + pasted.length, length: 0))
        return true
    }

    /// Edit ▸ Paste and ⌘V stay on for a pasteboard holding only an image
    /// or files: a plain-text view turns Paste off for them, and ⌘V beeped.
    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(paste(_:)), isEditable, onPastedAttachment != nil,
           ComposeAttachmentDrop.mayAttachOnPaste(.general) { return true }
        return super.validateUserInterfaceItem(item)
    }

    /// ⌘V: copied files or an image go to `onPastedAttachment` when set; a
    /// pasteboard with HTML or RTF goes to `onRichPaste` when set (nothing
    /// is read or converted here); otherwise, or when it declines, the
    /// usual plain-text paste.
    override func paste(_ sender: Any?) {
        let pasteboard = NSPasteboard.general
        if let onPastedAttachment,
           let attachment = ComposeAttachmentDrop.pastedAttachment(from: pasteboard) {
            onPastedAttachment(attachment)
            return
        }
        if let onRichPaste, pasteboard.availableType(from: [.html, .rtf]) != nil,
           onRichPaste(pasteboard) { return }
        super.paste(sender)
    }

    /// Bounds on what is read from the pasteboard (`SignaturePaste.maxRawLength`).
    static let maxPastedHTMLBytes = SignaturePaste.maxRawLength
    static let maxPastedRTFBytes = 200_000

    /// What a rich paste carries, read on the main thread within the bounds
    /// above: HTML as the pasteboard decodes it (any encoding), or RTF bytes
    /// for `html(from:)` to convert off the main thread.
    enum RichPayload: Sendable {
        case html(String)
        case rtf(Data)
    }

    static func richPayload(from pasteboard: NSPasteboard) -> RichPayload? {
        if let data = pasteboard.data(forType: .html) {
            guard data.count <= maxPastedHTMLBytes,
                  let html = pasteboard.string(forType: .html) else { return nil }
            return .html(html)
        }
        guard let rtf = pasteboard.data(forType: .rtf), rtf.count <= maxPastedRTFBytes else { return nil }
        return .rtf(rtf)
    }

    /// The payload as HTML: RTF converted by AppKit (most of RTF's look then
    /// sits in CSS classes, which the signature filter drops).
    nonisolated static func html(from payload: RichPayload) -> String? {
        switch payload {
        case .html(let html):
            return html
        case .rtf(let rtf):
            guard let text = NSAttributedString(rtf: rtf, documentAttributes: nil),
                  let data = try? text.data(
                    from: NSRange(location: 0, length: text.length),
                    documentAttributes: [.documentType: NSAttributedString.DocumentType.html])
            else { return nil }
            return String(data: data, encoding: .utf8)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // ⌘K is owned by ComposeView's link sheet (local key monitor) — not
        // in the table, or the sheet never opens.
        guard let format = ComposeFormatKeys.format(
            keyCode: event.keyCode,
            characters: event.charactersIgnoringModifiers ?? "",
            command: flags.contains(.command), shift: flags.contains(.shift),
            option: flags.contains(.option), control: flags.contains(.control))
        else { return super.performKeyEquivalent(with: event) }
        switch format {
        case .bold: onFormat?(.bold)
        case .italic: onFormat?(.italic)
        case .strikethrough: onFormat?(.strikethrough)
        case .code: onFormat?(.code)
        case .math: onFormat?(.math)
        case .heading1: onFormat?(.heading1)
        case .heading2: onFormat?(.heading2)
        case .heading3: onFormat?(.heading3)
        case .bullet: onFormat?(.bullet)
        case .quote: onFormat?(.quote)
        case .underline: onFormat?(.underline)
        case .numbered: onFormat?(.numbered)
        case .indentMore: onFormat?(.indentMore)
        case .indentLess: onFormat?(.indentLess)
        case .removeFormatting: onFormat?(.removeFormatting)
        }
        return true
    }
}

// MARK: - Format toolbar

extension ComposeToolbarItem {
    /// The editor action of a format item; nil for the other tools. Link
    /// lives on the dedicated footer button (⌘K sheet), not here.
    var formatAction: ComposeBodyEditor.FormatAction? {
        switch self {
        case .bold: return .bold
        case .italic: return .italic
        case .strikethrough: return .strikethrough
        case .code: return .code
        case .heading: return .heading1
        case .quote: return .quote
        case .bullet: return .bullet
        case .math: return .math
        case .attach, .link, .drive, .signature, .snippets, .ai: return nil
        }
    }
}
