import Foundation

/// How many photos to file per day, and how many were filed today.
/// Saved on the device.
struct DailyGoal {
    static let choices = [10, 25, 50, 100, 200]

    private(set) var target: Int
    private(set) var doneToday: Int
    private var day: Date

    private static let targetKey = "dailyGoal.target"
    private static let doneKey = "dailyGoal.done"
    private static let dayKey = "dailyGoal.day"

    init() {
        let defaults = UserDefaults.standard
        let savedTarget = defaults.integer(forKey: Self.targetKey)
        target = savedTarget > 0 ? savedTarget : 25
        doneToday = defaults.integer(forKey: Self.doneKey)
        day = defaults.object(forKey: Self.dayKey) as? Date ?? .distantPast
        startNewDayIfNeeded()
    }

    var fraction: Double { min(1, Double(doneToday) / Double(target)) }
    var isReached: Bool { doneToday >= target }

    mutating func startNewDayIfNeeded() {
        guard !Calendar.current.isDateInToday(day) else { return }
        day = Date()
        doneToday = 0
        save()
    }

    /// Returns how much the count really changed, because it never goes below
    /// zero. Undo reverses exactly that much.
    @discardableResult
    mutating func change(by amount: Int) -> Int {
        startNewDayIfNeeded()
        let before = doneToday
        doneToday = max(0, doneToday + amount)
        save()
        return doneToday - before
    }

    mutating func setTarget(_ newTarget: Int) {
        target = newTarget
        save()
    }

    private func save() {
        let defaults = UserDefaults.standard
        defaults.set(target, forKey: Self.targetKey)
        defaults.set(doneToday, forKey: Self.doneKey)
        defaults.set(day, forKey: Self.dayKey)
    }
}
