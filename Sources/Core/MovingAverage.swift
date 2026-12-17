import Foundation

/// Mean of the last `window` values.
struct MovingAverage {
    let window: Int
    private(set) var values: [Double] = []

    init(window: Int) {
        self.window = max(1, window)
    }

    /// Adds a value and returns the mean of the window.
    mutating func add(_ value: Double) -> Double {
        values.append(value)
        if values.count > window { values.removeFirst(values.count - window) }
        return values.reduce(0, +) / Double(values.count)
    }

    mutating func reset() {
        values.removeAll()
    }
}
