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

    static let unreadId = "chatPanel.unreadLine"
    /// The whole content, padding included. The last row is not the end: a
    /// view that stops a few points short of it no longer follows.
    private static let contentId = "chatPanel.content"

    private var editing: Bool { shell.editing?.spaceId == spaceId }

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            ScrollView { content.scrollTargetLayout().id(Self.contentId) }
                .defaultScrollAnchor(.bottom)
                // A message being edited stays where it is.
                .defaultScrollAnchor(editing ? nil : .bottom, for: .sizeChanges)
                // Read only: a two-way `scrollPosition(id:)` holds the message
                // it last saw at the top, and goes back to it at every change.
                .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) { ids in
                    if placed { shell.scrollAnchors[spaceId] = ids.first }
                }
                .onScrollGeometryChange(for: AskAILayout.ScrollMetrics.self) {
                    .init(offsetY: $0.contentOffset.y, containerHeight: $0.containerSize.height,
                          contentHeight: $0.contentSize.height)
                } action: { old, new in
                    guard placed else { return }
                    // Only a scroll leaves the end, never a size that changes.
                    let resized = old.containerHeight != new.containerHeight || abs(old.offsetY - new.offsetY) <= 0.5
                    if shell.atEnd, resized {
                        if !editing { scroll(proxy, to: nil) }
                    } else {
                        shell.atEnd = AskAILayout.isNearBottom(new)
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
        shell.atEnd = row == nil
        shell.scrollAnchors[spaceId] = row
        scroll(proxy, to: row)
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
