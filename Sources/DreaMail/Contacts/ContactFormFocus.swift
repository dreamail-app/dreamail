import SwiftUI

/// On the "Edit contact" form: reads the contact, and keeps its window's
/// `ContactsCard` and the form's focus in step. In Contacts/, so the unit
/// tests drive it.
struct ContactFormFocus: ViewModifier {
    let editor: ContactEditor
    let card: ContactsCard
    let people: ContactsIntegration
    let focus: FocusState<String?>.Binding
    static let firstField = "givenName"

    func body(content: Content) -> some View {
        content
            .task {
                await editor.load(people)
                if !Task.isCancelled, card.takesFormFocus() { focus.wrappedValue = Self.firstField }
            }
            // The address typed in goes (its minus button, or a newer version
            // from Google): with no focus, the next letters would be mail's.
            .onChange(of: editor.draft.emails.map(\.id.uuidString)) { old, new in
                if let field = focus.wrappedValue, old.contains(field), !new.contains(field) {
                    focus.wrappedValue = Self.firstField
                }
            }
            .onChange(of: focus.wrappedValue) { _, field in card.editorHasFocus = field != nil }
            .onDisappear { card.editorHasFocus = false }
    }
}
