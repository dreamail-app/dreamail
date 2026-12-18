import Foundation

/// One shared, persisted scale ladder for Settings and the text-size commands.
/// Keeping the values discrete avoids floating-point drift after repeated Cmd +
/// or Cmd − presses and lets Settings always select a real option.
enum AppFontScale {
    struct Option: Identifiable {
        let value: Double
        let title: String
        var id: Double { value }
    }

    static let options: [Option] = [
        .init(value: 0.7, title: "Smallest"),
        .init(value: 0.8, title: "Small"),
        .init(value: 0.9, title: "Default"),
        .init(value: 1.0, title: "Large"),
        .init(value: 1.15, title: "Extra Large"),
        .init(value: 1.3, title: "Huge"),
        .init(value: 1.45, title: "Largest"),
    ]

    /// What a user who never chose a size gets (the "Default" step).
    static let defaultValue = 0.9

    static func closest(_ value: Double) -> Double {
        options.min { abs($0.value - value) < abs($1.value - value) }?.value ?? defaultValue
    }

    static func step(_ value: Double, direction: Int) -> Double {
        let current = closest(value)
        guard let index = options.firstIndex(where: { $0.value == current }) else {
            return current
        }
        let next = min(max(index + direction, 0), options.count - 1)
        return options[next].value
    }
}
