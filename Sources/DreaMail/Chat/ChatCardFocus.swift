import SwiftUI

/// On a text field of the card: its window's `ChatCard` knows when it has the
/// focus. A field that goes away while typed in (the edit saved, the account
/// refused, the space left) leaves the focus in the card: with none, the next
/// letters would be mail's shortcuts. In Chat/, so the unit tests drive it.
struct ChatCardFocus: ViewModifier {
    let card: ChatCard
    let field: ReferenceWritableKeyPath<ChatCard, Bool>
    let focused: Bool

    func body(content: Content) -> some View {
        content
            // Scrolled away and back with the focus: nothing changes then.
            .onAppear { if focused { card[keyPath: field] = true } }
            .onChange(of: focused) { card[keyPath: field] = focused }
            .onDisappear {
                guard card[keyPath: field] else { return }
                card[keyPath: field] = false
                // Once the field is gone; not when another took the focus (the
                // list's first responder can be the window too).
                DispatchQueue.main.async {
                    guard !card.listFocused, let view = card.view, let window = view.window,
                          window.firstResponder === window else { return }
                    window.makeFirstResponder(view)
                }
            }
    }
}
