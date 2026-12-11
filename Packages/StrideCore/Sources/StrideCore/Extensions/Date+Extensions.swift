import Foundation

extension Date {
    /// Monday of the week containing this date.
    public var startOfWeek: Date {
        var cal = Calendar.current
        cal.firstWeekday = 2 // Monday
        let components = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: self)
        return cal.date(from: components) ?? self
    }

    public var startOfDay: Date {
        Calendar.current.startOfDay(for: self)
    }

    public var isToday: Bool {
        Calendar.current.isDateInToday(self)
    }

    public var isTomorrow: Bool {
        Calendar.current.isDateInTomorrow(self)
    }

    public func adding(days: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: days, to: self) ?? self
    }

    public func adding(weeks: Int) -> Date {
        Calendar.current.date(byAdding: .weekOfYear, value: weeks, to: self) ?? self
    }
}

extension Calendar {
    /// The current calendar with weeks from Monday, as the app's week strip, plan weeks and
    /// Home's "This week" count them. The US calendar starts on Sunday, which put a Sunday
    /// run in Home's chart week but not in "This week" (Jacob, 2026-12-11: 7.9 vs 5.4 mi).
    public static var mondayFirst: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }
}
