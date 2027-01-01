import AppKit
import SwiftUI
import XCTest

/// `ChatCardFocus` on real text fields, in windows that are never shown.
@MainActor
final class ChatCardFocusTests: XCTestCase {
    @Observable
    final class Model {
        var editing = true
        var composing = true
        var composeRequest = 0
        var text = ""
    }

    /// The card's view behind its two fields, as in the panel.
    private struct Card: View {
        let card: ChatCard
        let model: Model
        @FocusState private var edit: Bool
        @FocusState private var compose: Bool

        var body: some View {
            @Bindable var model = model
            VStack {
                if model.editing {
                    TextField("Edit", text: $model.text).focused($edit)
                        .modifier(ChatCardFocus(card: card, field: \.editFocused, focused: edit))
                }
                if model.composing {
                    TextField("Compose", text: $model.text).focused($compose)
                        .modifier(ChatCardFocus(card: card, field: \.composeFocused, focused: compose))
                        .onChange(of: model.composeRequest) { compose = true }
                }
            }
            .frame(width: 200, height: 100)
            .background(Anchor(card: card))
        }
    }

    private struct Anchor: NSViewRepresentable {
        final class View: NSView { override var acceptsFirstResponder: Bool { true } }
        let card: ChatCard
        func makeNSView(context: Context) -> View { let view = View(); card.view = view; return view }
        func updateNSView(_ view: View, context: Context) {}
    }

    private func makeWindow() -> (window: NSWindow, card: ChatCard, model: Model) {
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 200, height: 100), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let card = ChatCard(), model = Model()
        window.contentView = NSHostingView(rootView: Card(card: card, model: model))
        settle(window)
        return (window, card, model)
    }

    private func settle(_ window: NSWindow) {
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    /// Clicks in the edit field (0) or the compose field (1), from the top.
    private func focus(_ index: Int, in window: NSWindow) {
        func fields(_ view: NSView) -> [NSTextField] {
            (view as? NSTextField).map { [$0] } ?? view.subviews.flatMap(fields)
        }
        let all = fields(window.contentView!).sorted {
            $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY
        }
        XCTAssertTrue(window.makeFirstResponder(all[index]))
        settle(window)
    }

    func testClosingAWindowLeavesTheOnesFocusedField() {
        let a = makeWindow(), b = makeWindow()
        focus(0, in: b.window)
        XCTAssertTrue(b.card.editFocused)
        focus(1, in: a.window)
        XCTAssertTrue(a.card.composeFocused)
        XCTAssertFalse(a.card.editFocused)
        b.window.contentView = nil
        settle(b.window)
        XCTAssertFalse(b.card.editFocused)
        XCTAssertTrue(a.card.composeFocused, "typing goes on in the other window")
        XCTAssertTrue(a.window.firstResponder is NSTextView)
    }

    func testAFieldThatGoesAwayLeavesTheFocusInTheCard() {
        for index in [0, 1] {
            let w = makeWindow()
            focus(index, in: w.window)
            if index == 0 { w.model.editing = false } else { w.model.composing = false }
            settle(w.window)
            XCTAssertTrue(w.window.firstResponder === w.card.view, "field \(index)")
            XCTAssertFalse(w.card.editFocused || w.card.composeFocused)
        }
    }

    /// Esc in an edit goes back to the compose field: it keeps the focus. A
    /// field that goes away without the focus takes none.
    func testTheFocusAskedForMeanwhileWins() {
        let w = makeWindow()
        focus(0, in: w.window)
        w.model.editing = false
        w.model.composeRequest += 1
        settle(w.window)
        XCTAssertTrue(w.card.composeFocused)
        XCTAssertTrue(w.window.firstResponder is NSTextView)
        let other = makeWindow()
        other.window.makeFirstResponder(nil)
        settle(other.window)
        other.model.editing = false
        settle(other.window)
        XCTAssertTrue(other.window.firstResponder === other.window)
    }
}
