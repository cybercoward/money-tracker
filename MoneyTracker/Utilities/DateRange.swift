import Foundation

enum ReportPeriod: String, CaseIterable, Identifiable, Sendable {
    case week
    case month
    case year

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .week: String(localized: "period.week")
        case .month: String(localized: "period.month")
        case .year: String(localized: "period.year")
        }
    }

    var component: Calendar.Component {
        switch self {
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }
}

/// Half-open date interval `[start, end)`. Half-open avoids double counting at midnight
/// boundaries and sidesteps "23:59:59" end-of-day hacks.
struct DateRange: Equatable, Sendable {
    let start: Date
    let end: Date

    func contains(_ date: Date) -> Bool {
        date >= start && date < end
    }

    /// The calendar period (week / month / year) containing `date`.
    static func containing(_ date: Date, period: ReportPeriod, calendar: Calendar = .current) -> DateRange {
        let interval = calendar.dateInterval(of: period.component, for: date)
            ?? DateInterval(start: calendar.startOfDay(for: date), duration: 86_400)
        return DateRange(start: interval.start, end: interval.end)
    }

    static func month(year: Int, month: Int, calendar: Calendar = .current) -> DateRange {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = 1
        let first = calendar.date(from: comps) ?? Date()
        return containing(first, period: .month, calendar: calendar)
    }

    /// The same kind of period, shifted by `offset` units (negative = past).
    func shifted(by offset: Int, period: ReportPeriod, calendar: Calendar = .current) -> DateRange {
        let newStart = calendar.date(byAdding: period.component, value: offset, to: start) ?? start
        return .containing(newStart, period: period, calendar: calendar)
    }

    /// Sub-intervals used as chart buckets: days for week/month, months for year.
    func buckets(for period: ReportPeriod, calendar: Calendar = .current) -> [DateRange] {
        let step: Calendar.Component = period == .year ? .month : .day
        var result: [DateRange] = []
        var cursor = start
        while cursor < end {
            guard let next = calendar.date(byAdding: step, value: 1, to: cursor) else { break }
            result.append(DateRange(start: cursor, end: min(next, end)))
            cursor = next
        }
        return result
    }
}

extension Calendar {
    func yearAndMonth(of date: Date) -> (year: Int, month: Int) {
        let comps = dateComponents([.year, .month], from: date)
        return (comps.year ?? 2000, comps.month ?? 1)
    }
}
