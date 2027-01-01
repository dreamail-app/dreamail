import SwiftUI

/// The scrolling of an open conversation, as Google Chat's: at the end it
/// stays at the end, whatever grows (a new message, a link's card that loads
/// later, the compose box); scrolled up to read, nothing moves; a message
/// sent from here always shows. Around the conversation's rows, each with
/// its message's id and a `Row` (the "Unread" line is in the row of the first
/// unread message). In Chat/, so the unit tests drive it.
struct ChatTranscriptScroll: ViewModifier {
    let shell: ChatShell
    let card: ChatCard
    let spaceId: String
    let messages: [ChatMessageItem]
    /// The opening position is set, once the first messages are there. Until
    /// then the view passes by other places, which are not recorded.
    @State private var placed = false
    /// This view is at the end, and stays there. Its own: another window may
    /// show the same conversation further up.
    @State private var atEnd = true
    @State private var layout = Layout()

    /// The whole content, padding included. The last row is not the end: a
    /// view that stops a few points short of it no longer follows.
    private static let contentId = "chatPanel.content"

    /// Not one whose message is gone (deleted elsewhere): no row to hold.
    private var editing: Bool {
        guard let open = shell.editing, open.spaceId == spaceId else { return false }
        return messages.contains { $0.id == open.messageId }
    }

    func body(content: Content) -> some View {
        // Here, before the new rows are laid out: after, the place is lost.
        let _ = layout.update(messages, holds: placed && (!atEnd || editing))
        ScrollViewReader { proxy in
            ScrollView {
                content.scrollTargetLayout()
                    .coordinateSpace(.named(Self.contentId))
                    .environment(\.chatTranscriptLayout, layout)
                    .background { MessageScrollHold.Marker(hold: layout.content) }
                    .id(Self.contentId)
            }
                .defaultScrollAnchor(.bottom)
                // A message being edited stays where it is (nil would mean
                // the anchor above).
                .defaultScrollAnchor(editing ? .top : .bottom, for: .sizeChanges)
                // Read only: a two-way `scrollPosition(id:)` holds the message
                // it last saw at the top, and goes back to it at every change.
                .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) { ids in
                    if placed, layout.held == nil { shell.scrollAnchors[spaceId] = Self.top(of: ids, in: messages) }
                }
                .onScrollGeometryChange(for: AskAILayout.ScrollMetrics.self) {
                    .init(offsetY: $0.contentOffset.y, containerHeight: $0.containerSize.height,
                          contentHeight: $0.contentSize.height)
                } action: { old, new in
                    layout.metrics = new
                    guard placed, layout.held == nil else { return }
                    // Only a scroll leaves the end, never a size that changes.
                    let resized = old.containerHeight != new.containerHeight
                        || (old.contentHeight != new.contentHeight && abs(old.offsetY - new.offsetY) <= 0.5)
                    if atEnd, resized, !editing {
                        scroll(proxy, to: nil)
                    } else {
                        noteEnd(new, follows: atEnd && resized)
                    }
                }
                // Empty, its end is in view.
                .onAppear { if messages.isEmpty { card.atEnd = true } else { place(proxy) } }
                // The first messages of a transcript that loads after opening.
                .onChange(of: messages.isEmpty) { _, empty in if !placed, !empty { place(proxy) } }
                // Rows came in or left above: back to those on screen.
                .onChange(of: messages.first?.id) {
                    if let held = layout.held { scroll(proxy, to: held.row, at: held.anchor) }
                }
                // After the one above: a send in the same update wins.
                .onChange(of: shell.sends[spaceId]) { scroll(proxy, to: nil) }
                .onChange(of: editing) { _, open in if !open, atEnd { scroll(proxy, to: nil) } }
                .onChange(of: shell.editing) { _, open in
                    guard let open, open.spaceId == spaceId else { return }
                    withAnimation { proxy.scrollTo(open.messageId) }
                }
        }
    }

    /// Restored from the bar (or a layout change): where it was. Else the
    /// "Unread" line when there are unread messages, else the end.
    private func place(_ proxy: ScrollViewProxy) {
        let unread = messages.first(where: \.unread)?.id
        let row = (shell.atEnd ? nil : shell.scrollAnchors[spaceId]) ?? unread
        atEnd = row == nil
        card.atEnd = atEnd
        shell.atEnd = atEnd
        shell.scrollAnchors[spaceId] = row
        scroll(proxy, to: row)
    }

    /// What is below the view is seen when the end comes into it. `follows`:
    /// held by an edit, the view goes back to the end after it, in view or not.
    private func noteEnd(_ metrics: AskAILayout.ScrollMetrics, follows: Bool) {
        let before = card.atEnd
        card.atEnd = AskAILayout.isNearBottom(metrics)
        shell.atEnd = card.atEnd
        atEnd = follows || card.atEnd
        if card.atEnd, !before { shell.markSeen() }
    }

    /// The topmost of the visible rows: after a width change they come in no
    /// certain order.
    static func top(of ids: [String], in messages: [ChatMessageItem]) -> String? {
        messages.first { ids.contains($0.id) }?.id
    }

    /// `row` at `anchor`, or the end. Again after layout, twice: rows not laid
    /// out yet are estimates, and the first pass lays out those it lands on.
    private func scroll(_ proxy: ScrollViewProxy, to row: String?, at anchor: UnitPoint = .top) {
        func go() { proxy.scrollTo(row ?? Self.contentId, anchor: row == nil ? .bottom : anchor) }
        go()
        DispatchQueue.main.async {
            go()
            DispatchQueue.main.async {
                go()
                placed = true
                layout.held = nil
                // No scroll says so when the "Unread" line and the end are both
                // in view, or when rows held in place push the end out of it.
                if let metrics = layout.metrics { noteEnd(metrics, follows: atEnd) }
            }
        }
    }

    /// On each message's row: tells the view where it is.
    struct Row: ViewModifier {
        let id: String
        @Environment(\.chatTranscriptLayout) private var layout

        func body(content: Content) -> some View {
            // In the content, not in the view: nothing to do on a scroll.
            content.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ChatTranscriptScroll.contentId)) }
                action: { layout?.rows[id] = $0 }
                .onAppear { layout?.shown.insert(id) }
                .onDisappear { layout?.shown.remove(id) }
        }
    }

    /// Where the rows are. Not observed: only read to keep the place when
    /// rows come in or leave above.
    @MainActor
    final class Layout {
        /// Also of rows scrolled out of the view: SwiftUI keeps them, and
        /// does not report the same place again when they come back.
        var rows: [String: CGRect] = [:]
        var shown: Set<String> = []
        var metrics: AskAILayout.ScrollMetrics?
        /// Only for its view behind the content, which knows what is on
        /// screen: SwiftUI may not report the last of several scrolls.
        let content = MessageScrollHold()
        private var messages: [ChatMessageItem] = []
        /// The row to put back, and where: the same point of the row and of
        /// the view (`scrollTo`'s anchor).
        var held: (row: String, anchor: UnitPoint)?

        /// Rows came in or left above: older messages, or the oldest of a full
        /// window, one for each that arrives.
        func update(_ new: [ChatMessageItem], holds: Bool) {
            defer { messages = new }
            // Not those of messages that left.
            if rows.count > new.count {
                let ids = Set(new.map(\.id))
                rows = rows.filter { ids.contains($0.key) }
            }
            guard holds, held == nil, let first = new.first?.id, first != messages.first?.id,
                  let marker = content.marker, let clip = marker.enclosingScrollView?.contentView else { return }
            let view = marker.convert(clip.bounds, from: clip)
            // The topmost on screen, unless it is gone.
            guard let top = messages.first(where: { message in
                shown.contains(message.id) && (rows[message.id]?.maxY ?? -.infinity) > view.minY
                    && new.contains { $0.id == message.id }
            })?.id, let row = rows[top] else { return }
            // Not within 0...1 for a row partly out of the view.
            let room = view.height - row.height
            held = (top, abs(room) > 1 ? UnitPoint(x: 0, y: (row.minY - view.minY) / room) : .top)
        }
    }
}

extension EnvironmentValues {
    @Entry fileprivate var chatTranscriptLayout: ChatTranscriptScroll.Layout?
}
