import SwiftUI

/// The scrolling of an open conversation, as Google Chat's: at the end it
/// stays at the end, whatever grows (a new message, a link's card that loads
/// later, the compose box); scrolled up to read, nothing moves; a message
/// sent from here always shows. Around the conversation's rows, each with
/// its message's id. In Chat/, so the unit tests drive it.
struct ChatTranscriptScroll: ViewModifier {
    let shell: ChatShell
    let spaceId: String
    let messages: [ChatMessageItem]
    /// The opening position is set, once the first messages are there. Until
    /// then the view passes by other places, which are not recorded.
    @State private var placed = false
    /// This view is at the end, and stays there. Its own: another window may
    /// show the same conversation further up.
    @State private var atEnd = true

    static let unreadId = "chatPanel.unreadLine"
    /// The whole content, padding included. The last row is not the end: a
    /// view that stops a few points short of it no longer follows.
    private static let contentId = "chatPanel.content"

    /// Not one whose message is gone (deleted elsewhere): no row to hold.
    private var editing: Bool {
        guard let open = shell.editing, open.spaceId == spaceId else { return false }
        return messages.contains { $0.id == open.messageId }
    }

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            ScrollView { content.scrollTargetLayout().id(Self.contentId) }
                .defaultScrollAnchor(.bottom)
                // A message being edited stays where it is (nil would mean
                // the anchor above).
                .defaultScrollAnchor(editing ? .top : .bottom, for: .sizeChanges)
                // Read only: a two-way `scrollPosition(id:)` holds the message
                // it last saw at the top, and goes back to it at every change.
                .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) { ids in
                    if placed { shell.scrollAnchors[spaceId] = Self.top(of: ids, in: messages) }
                }
                .onScrollGeometryChange(for: AskAILayout.ScrollMetrics.self) {
                    .init(offsetY: $0.contentOffset.y, containerHeight: $0.containerSize.height,
                          contentHeight: $0.contentSize.height)
                } action: { old, new in
                    guard placed else { return }
                    // Only a scroll leaves the end, never a size that changes.
                    let resized = old.containerHeight != new.containerHeight
                        || (old.contentHeight != new.contentHeight && abs(old.offsetY - new.offsetY) <= 0.5)
                    if atEnd, resized {
                        if !editing { scroll(proxy, to: nil) }
                    } else {
                        atEnd = AskAILayout.isNearBottom(new)
                        shell.atEnd = atEnd
                    }
                }
                .onAppear { if !messages.isEmpty { place(proxy) } }
                // The first messages of a transcript that loads after opening.
                .onChange(of: messages.isEmpty) { _, empty in if !placed, !empty { place(proxy) } }
                .onChange(of: shell.sends[spaceId]) { scroll(proxy, to: nil) }
                .onChange(of: shell.editing) { _, open in
                    guard let open, open.spaceId == spaceId else { return }
                    withAnimation { proxy.scrollTo(open.messageId) }
                }
        }
    }

    /// Restored from the bar (or a layout change): where it was. Else the
    /// "Unread" line when there are unread messages, else the end.
    private func place(_ proxy: ScrollViewProxy) {
        let unread = messages.contains(where: \.unread) ? Self.unreadId : nil
        let row = (shell.atEnd ? nil : shell.scrollAnchors[spaceId]) ?? unread
        atEnd = row == nil
        shell.atEnd = atEnd
        shell.scrollAnchors[spaceId] = row
        scroll(proxy, to: row)
    }

    /// The topmost of the visible rows: after a width change they come in no
    /// certain order. The "Unread" line is above an unread message.
    static func top(of ids: [String], in messages: [ChatMessageItem]) -> String? {
        let first = messages.first { ids.contains($0.id) }
        return first?.unread == true && ids.contains(unreadId) ? unreadId : first?.id
    }

    /// `row` at the top, or the end. Again after layout, twice: rows not laid
    /// out yet are estimates, and the first pass lays out those it lands on.
    private func scroll(_ proxy: ScrollViewProxy, to row: String?) {
        func go() { proxy.scrollTo(row ?? Self.contentId, anchor: row == nil ? .bottom : .top) }
        go()
        DispatchQueue.main.async {
            go()
            DispatchQueue.main.async { go(); placed = true }
        }
    }
}
